use super::*;

impl<T: Transport> Client<T> {
    fn schedule_context(&self, id: &str, chat: &str) -> Value {
        purpose(
            "scheduled-message-sender-copy",
            json!({"schedule_id":id,"conversation_id":chat,"owner_id":self.account["id"]}),
        )
    }

    pub fn scheduled_messages(&mut self, chat: Option<&str>) -> Result<Value> {
        let response = match chat {
            Some(chat) => self.query("/scheduled-messages", "chat_id", chat)?,
            None => self.get("/scheduled-messages")?,
        };
        let mut items = array(&response["items"])?.clone();
        for item in &mut items {
            let copy = item
                .as_object_mut()
                .context("invalid_schedule")?
                .remove("sender_copy");
            if let Some(copy) = copy.filter(|copy| !copy.is_null()) {
                let context = self.schedule_context(text(&item["id"])?, text(&item["chat_id"])?);
                if let Ok(opened) = crypto(
                    json!({"key":self.master,"envelope":copy,"context":context}),
                    "open",
                ) {
                    item["body"] = decode_json(&opened["plaintext"])?;
                }
            }
        }
        Ok(json!({"items":items}))
    }

    /// The caller commits the journal before `commit_message_schedule` is allowed to upload the
    /// packet. Even a failed or cancelled schedule must spend its MLS sending generation.
    pub fn prepare_message_schedule(&mut self, args: &Value) -> Result<Value> {
        self.healthy()?;
        let chat = text(&args["chat_id"])?;
        let revision = args["revision"].as_i64().unwrap_or(0);
        let id = match args["id"].as_str() {
            Some(id) => {
                let parsed = uuid::Uuid::parse_str(id).context("invalid_schedule_id")?;
                ensure!(parsed.to_string() == id, "invalid_schedule_id");
                id.to_owned()
            }
            None => uid(),
        };
        let mut body = if args["due_at"].is_null() {
            let scheduled = self.scheduled_messages(Some(chat))?;
            let item = array(&scheduled["items"])?
                .iter()
                .find(|item| {
                    item["id"] == id
                        && item["revision"] == revision
                        && item["status"] == "waiting_for_sender"
                })
                .context("scheduled_message_changed")?;
            item["body"].clone()
        } else {
            let content = text(&args["text"])?;
            ensure!(!content.trim().is_empty(), "empty_message");
            let mut body = json!({"text": content});
            if let Some(reply) = args["reply_to"].as_str() {
                body["reply_to"] = json!(reply);
            }
            if let Some(shared) = crate::shared_items::attached(&args["shared"]) {
                body["shared"] = shared;
            }
            let mentions = crate::mentions::attached_to(content, &args["mentions"]);
            if !mentions.is_empty() {
                body["mentions"] = json!(mentions);
            }
            if !args["link_preview"].is_null() {
                let preview = crate::link_preview::attached_to(content, &args["link_preview"])
                    .context("invalid_link_preview")?;
                body["link_preview"] = json!(preview);
            }
            body
        };
        ensure!(
            body.is_object() && body["text"].is_string(),
            "scheduled_message_unavailable"
        );
        if !self.state["outbox"].is_null() {
            self.retry_outbox()?;
        }
        let mut info = self.get(&format!("/chats/{chat}"))?;
        self.sync_chat(chat)?;
        if self.remove_leavers(chat, &info)? {
            info = self.get(&format!("/chats/{chat}"))?;
            self.sync_chat(chat)?;
        }
        if self.community_cutover(chat, &info)? {
            info = self.get(&format!("/chats/{chat}"))?;
            self.sync_chat(chat)?;
        }
        let current = self.get(&format!("/chats/{chat}"))?;
        ensure!(
            info["epoch_id"] == current["epoch_id"],
            "409: stale_archive_epoch"
        );
        let info = current;
        ensure!(
            info["community_moderation"]["tier"] != "cloud_review",
            "409: community_cloud_schedule_unavailable"
        );
        self.remember_chat_roles(chat, &info);
        let expires_in = if args["due_at"].is_null() {
            body["expires_in"].as_u64()
        } else {
            self.apply_timer(chat, &mut body)?
        };
        let sender_copy = crypto(
            json!({"key":self.master,"plaintext":encoded(canonical(&body)?),
                   "context":self.schedule_context(&id, chat)}),
            "seal",
        )?;
        let (request, next_state) =
            self.prepare_chat_application(chat, &uid(), &info, &body, expires_in, json!({}))?;
        self.state["groups"][chat] = next_state;
        self.state["pending_message_schedules"][&id] = json!({
            "id":id, "chat_id":chat,"due_at":args["due_at"],"revision":revision,
            "request":request,"sender_copy":sender_copy,
        });
        self.persist()?;
        Ok(json!({"id":id}))
    }

    pub fn commit_message_schedule(&mut self, id: &str) -> Result<Value> {
        self.healthy()?;
        let mut pending = self.state["pending_message_schedules"][id].clone();
        ensure!(pending["id"] == id, "scheduled_message_changed");
        pending
            .as_object_mut()
            .context("invalid_schedule")?
            .remove("id");
        let result = self.call(
            "PUT",
            &format!("/scheduled-messages/{id}"),
            Some(pending),
            BTreeMap::new(),
        );
        if let Some(items) = self.state["pending_message_schedules"].as_object_mut() {
            items.remove(id);
        }
        self.persist()?;
        result
    }

    pub fn cancel_message_schedule(&mut self, id: &str) -> Result<Value> {
        self.call(
            "DELETE",
            &format!("/scheduled-messages/{id}"),
            None,
            BTreeMap::new(),
        )
    }
}

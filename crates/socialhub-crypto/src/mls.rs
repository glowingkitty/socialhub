//! Library-neutral persisted-state adapter. Returned snapshots are PRIVATE CLIENT DATA.
use crate::{b64, bytes, string};
use anyhow::{bail, ensure, Context, Result};
use mls_rs::{CipherSuiteProvider, CryptoProvider};
use mls_rs_core::{
    crypto::SignatureSecretKey,
    group::{EpochRecord, GroupState, GroupStateStorage},
    key_package::KeyPackageData,
};
use openmls::prelude::*;
use openmls_basic_credential::SignatureKeyPair;
use openmls_rust_crypto::OpenMlsRustCrypto;
use openmls_traits::OpenMlsProvider;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{
    collections::BTreeMap,
    convert::Infallible,
    sync::{Arc, Mutex},
};
use tls_codec::{Deserialize as TlsDeserialize, Serialize as TlsSerialize};
use zeroize::Zeroizing;

/// Classical suite of the `openmls` adapter (existing chats).
const CLASSICAL_SUITE: Ciphersuite = Ciphersuite::MLS_128_DHKEMX25519_AES128GCM_SHA256_Ed25519;
/// Hybrid post-quantum suite of the `openmls-pq` adapter (docs/reports/post-quantum.md §4.5):
/// X-Wing (ML-KEM-768 + X25519) HPKE, AES-256-GCM, SHA-384, Ed25519. OpenMLS's provisional code
/// point 0x004E (draft-ietf-mls-pq-ciphersuites-08 assigns 0x0011): only OpenMLS clients share it,
/// which every SocialHub client is. A group keeps the suite it was created with, so the adapter
/// only matters for new key packages and new groups; OpenMLS rejects adding a classical key
/// package to a hybrid group, so a group can never be downgraded.
const PQ_SUITE: Ciphersuite = Ciphersuite::MLS_128_MLKEM768X25519_AES256GCM_SHA384_Ed25519;
#[derive(Serialize, Deserialize)]
struct OpenState {
    v: u8,
    signer: SignatureKeyPair,
    credential: CredentialWithKey,
    group_id: Option<String>,
    storage: BTreeMap<String, String>,
}
fn snapshot_open(
    p: &OpenMlsRustCrypto,
    s: &SignatureKeyPair,
    c: &CredentialWithKey,
    g: Option<&GroupId>,
) -> Result<Value> {
    let storage = p
        .storage()
        .values
        .read()
        .map_err(|_| anyhow::anyhow!("mls_rejected"))?
        .iter()
        .map(|(k, v)| (b64(k), b64(v)))
        .collect();
    Ok(serde_json::to_value(OpenState {
        v: 1,
        signer: serde_json::from_value(serde_json::to_value(s)?)?,
        credential: c.clone(),
        group_id: g.map(|g| b64(g.as_slice())),
        storage,
    })?)
}
/// Leaf capabilities. The hybrid suite must be listed explicitly: OpenMLS only adds the draft
/// PQ suites to its default list with its own `draft-ietf-mls-pq-ciphersuites` feature, which
/// would also pull in SQLite storage. Classical leaves keep OpenMLS's defaults.
fn capabilities(suite: Ciphersuite) -> Capabilities {
    if suite == PQ_SUITE {
        Capabilities::new(None, Some(&[PQ_SUITE]), None, None, None)
    } else {
        Capabilities::default()
    }
}
fn open_request(v: &Value, suite: Ciphersuite) -> Result<Value> {
    let action = string(v, "action")?;
    let p = OpenMlsRustCrypto::default();
    if action == "new" {
        let signer = SignatureKeyPair::new(suite.signature_algorithm())?;
        let credential = CredentialWithKey {
            credential: BasicCredential::new(string(v, "identity")?.as_bytes().to_vec()).into(),
            signature_key: signer.to_public_vec().into(),
        };
        let package = KeyPackage::builder()
            .leaf_node_capabilities(capabilities(suite))
            .build(suite, &p, &signer, credential.clone())?;
        return Ok(
            json!({"state":snapshot_open(&p,&signer,&credential,None)?,"key_package":b64(package.key_package().tls_serialize_detached()?)}),
        );
    }
    let state: OpenState = serde_json::from_value(v["state"].clone())?;
    ensure!(state.v == 1, "unsupported_format");
    {
        let mut storage = p
            .storage()
            .values
            .write()
            .map_err(|_| anyhow::anyhow!("mls_rejected"))?;
        for (k, val) in &state.storage {
            storage.insert(
                crate::bytes(&json!({"k":k}), "k")?,
                crate::bytes(&json!({"v":val}), "v")?,
            );
        }
    }
    let mut group = if action == "create" {
        MlsGroup::new_with_group_id(
            &p,
            &state.signer,
            &MlsGroupCreateConfig::builder()
                .ciphersuite(suite)
                .capabilities(capabilities(suite))
                .use_ratchet_tree_extension(true)
                .build(),
            GroupId::from_slice(string(v, "group_id")?.as_bytes()),
            state.credential.clone(),
        )?
    } else if action == "join" {
        let msg = MlsMessageIn::tls_deserialize_exact(bytes(v, "message")?)?;
        let welcome = match msg.extract() {
            MlsMessageBodyIn::Welcome(w) => w,
            _ => bail!("mls_rejected"),
        };
        StagedWelcome::new_from_welcome(
            &p,
            &MlsGroupJoinConfig::builder()
                .use_ratchet_tree_extension(true)
                .build(),
            welcome,
            None,
        )?
        .into_group(&p)?
    } else {
        let id = state.group_id.as_ref().context("missing_group")?;
        let id = GroupId::from_slice(&crate::bytes(&json!({"id":id}), "id")?);
        MlsGroup::load(p.storage(), &id)?.context("missing_group")?
    };
    if action == "join" {
        if let Some(expected) = v["group_id"].as_str() {
            ensure!(
                group.group_id().as_slice() == expected.as_bytes(),
                "wrong_group"
            );
        }
    }
    let mut result = json!({});
    match action {
        "create" | "join" | "members" => (),
        "add" => {
            // One device (`key_package`) or several in one commit (`key_packages`, groups).
            let mut kps = vec![];
            for raw in packages(v)? {
                kps.push(
                    KeyPackageIn::tls_deserialize_exact(raw)?
                        .validate(p.crypto(), ProtocolVersion::Mls10)?,
                );
            }
            let (commit, welcome, _) = group.add_members(&p, &state.signer, &kps)?;
            // Caller must atomically persist the returned state AND outbox before dispatching.
            group.merge_pending_commit(&p)?;
            result["message"] = json!(b64(commit.tls_serialize_detached()?));
            result["welcome"] = json!(b64(welcome.tls_serialize_detached()?));
        }
        "remove" => {
            let indices = if let Some(indices) = v["indices"].as_array() {
                indices
                    .iter()
                    .map(|i| i.as_u64().context("invalid_request"))
                    .collect::<Result<Vec<_>>>()?
            } else {
                vec![v["index"].as_u64().context("invalid_request")?]
            };
            ensure!(
                !indices.is_empty()
                    && indices.len() <= 100
                    && indices.iter().all(|i| *i <= u32::MAX as u64),
                "invalid_request"
            );
            let leaves = indices
                .iter()
                .map(|i| LeafNodeIndex::new(*i as u32))
                .collect::<Vec<_>>();
            let (commit, _, _) = group.remove_members(&p, &state.signer, &leaves)?;
            group.merge_pending_commit(&p)?;
            result["message"] = json!(b64(commit.tls_serialize_detached()?));
        }
        // A commit without membership changes (a fresh epoch, e.g. after someone without a
        // live device left a group).
        "update" => {
            let bundle = group.self_update(&p, &state.signer, LeafNodeParameters::default())?;
            group.merge_pending_commit(&p)?;
            result["message"] = json!(b64(bundle.commit().tls_serialize_detached()?));
        }
        "send" => {
            let msg = group.create_message(&p, &state.signer, &bytes(v, "plaintext")?)?;
            result["message"] = json!(b64(msg.tls_serialize_detached()?));
        }
        "receive" => {
            let data = bytes(v, "message")?;
            ensure!(data.len() <= 256 * 1024, "input_too_large");
            let msg = MlsMessageIn::tls_deserialize_exact(data)?.try_into_protocol_message()?;
            let processed = group.process_message(&p, msg)?;
            match processed.into_content() {
                ProcessedMessageContent::ApplicationMessage(m) => {
                    result["plaintext"] = json!(b64(m.into_bytes()));
                }
                ProcessedMessageContent::StagedCommitMessage(c) => {
                    group.merge_staged_commit(&p, *c)?;
                }
                _ => bail!("mls_rejected"),
            }
        }
        "export" => {
            result["key"] = json!(b64(group.export_secret(
                p.crypto(),
                "socialhub/archive/v1",
                string(v, "context")?.as_bytes(),
                32
            )?));
        }
        _ => bail!("invalid_request"),
    }
    result["members"]=json!(group.members().map(|m|json!({"index":m.index.u32(),"identity":String::from_utf8_lossy(m.credential.serialized_content()).to_string()})).collect::<Vec<_>>());
    result["epoch"] = json!(group.epoch().as_u64());
    // The suite the group really uses (calls and recovery check it, not what a server reports).
    result["suite"] = json!(if group.ciphersuite() == PQ_SUITE {
        "openmls-pq"
    } else {
        "openmls"
    });
    result["state"] = snapshot_open(&p, &state.signer, &state.credential, Some(group.group_id()))?;
    Ok(result)
}

#[derive(Clone, Default, Serialize, Deserialize)]
struct StoredGroup {
    state: Vec<u8>,
    epochs: BTreeMap<u64, Vec<u8>>,
}
#[derive(Clone, Default)]
struct Store(Arc<Mutex<BTreeMap<Vec<u8>, StoredGroup>>>);
impl GroupStateStorage for Store {
    type Error = Infallible;
    fn state(&self, id: &[u8]) -> std::result::Result<Option<Zeroizing<Vec<u8>>>, Self::Error> {
        Ok(self
            .0
            .lock()
            .unwrap()
            .get(id)
            .map(|r| Zeroizing::new(r.state.clone())))
    }
    fn epoch(
        &self,
        id: &[u8],
        epoch: u64,
    ) -> std::result::Result<Option<Zeroizing<Vec<u8>>>, Self::Error> {
        Ok(self
            .0
            .lock()
            .unwrap()
            .get(id)
            .and_then(|r| r.epochs.get(&epoch))
            .map(|b| Zeroizing::new(b.clone())))
    }
    fn max_epoch_id(&self, id: &[u8]) -> std::result::Result<Option<u64>, Self::Error> {
        Ok(self
            .0
            .lock()
            .unwrap()
            .get(id)
            .and_then(|r| r.epochs.keys().next_back().copied()))
    }
    fn write(
        &mut self,
        state: GroupState,
        inserts: Vec<EpochRecord>,
        updates: Vec<EpochRecord>,
    ) -> std::result::Result<(), Self::Error> {
        let mut map = self.0.lock().unwrap();
        let r = map.entry(state.id).or_default();
        r.state = state.data.to_vec();
        for ep in inserts.into_iter().chain(updates) {
            r.epochs.insert(ep.id, ep.data.to_vec());
        }
        while r.epochs.len() > 3 {
            let k = *r.epochs.keys().next().unwrap();
            r.epochs.remove(&k);
        }
        Ok(())
    }
}
#[derive(Serialize, Deserialize)]
struct RsState {
    v: u8,
    identity: mls_rs::identity::SigningIdentity,
    secret: SignatureSecretKey,
    key_packages: Vec<(Vec<u8>, KeyPackageData)>,
    groups: Vec<(Vec<u8>, StoredGroup)>,
    group_id: Option<Vec<u8>>,
}
fn rs_request(v: &Value) -> Result<Value> {
    let action = string(v, "action")?;
    let provider = mls_rs_crypto_rustcrypto::RustCryptoProvider::default();
    let suite = mls_rs::CipherSuite::CURVE25519_AES128;
    let kpstore = mls_rs::storage_provider::in_memory::InMemoryKeyPackageStorage::new();
    let store = Store::default();
    let (identity, secret, group_id) = if action == "new" {
        let (secret, public) = provider
            .cipher_suite_provider(suite)
            .context("invalid_request")?
            .signature_key_generate()?;
        let credential = mls_rs::identity::basic::BasicCredential::new(
            string(v, "identity")?.as_bytes().to_vec(),
        );
        (
            mls_rs::identity::SigningIdentity::new(credential.into_credential(), public),
            secret,
            None,
        )
    } else {
        let state: RsState = serde_json::from_value(v["state"].clone())?;
        ensure!(state.v == 1, "unsupported_format");
        for (id, kp) in state.key_packages {
            kpstore.insert(id, kp);
        }
        *store.0.lock().unwrap() = state.groups.into_iter().collect();
        (state.identity, state.secret, state.group_id)
    };
    let client = mls_rs::Client::builder()
        .identity_provider(mls_rs::identity::basic::BasicIdentityProvider)
        .crypto_provider(provider)
        .key_package_repo(kpstore.clone())
        .group_state_storage(store.clone())
        .signing_identity(identity.clone(), secret.clone(), suite)
        .build();
    let mut result = json!({});
    let id = if action == "new" {
        result["key_package"] = json!(b64(client
            .generate_key_package_message(Default::default(), Default::default(), None)?
            .to_bytes()?));
        None
    } else {
        let mut group = if action == "create" {
            client.create_group_with_id(
                string(v, "group_id")?.as_bytes().to_vec(),
                Default::default(),
                Default::default(),
                None,
            )?
        } else if action == "join" {
            client
                .join_group(
                    None,
                    &mls_rs::MlsMessage::from_bytes(&bytes(v, "message")?)?,
                    None,
                )?
                .0
        } else {
            client.load_group(group_id.as_ref().context("missing_group")?)?
        };
        if action == "join" {
            if let Some(expected) = v["group_id"].as_str() {
                ensure!(group.group_id() == expected.as_bytes(), "wrong_group");
            }
        }
        match action {
            "create" | "join" | "members" => (),
            "add" => {
                let mut builder = group.commit_builder();
                for raw in packages(v)? {
                    builder = builder.add_member(mls_rs::MlsMessage::from_bytes(&raw)?)?;
                }
                let commit = builder.build()?;
                group.apply_pending_commit()?;
                result["message"] = json!(b64(commit.commit_message.to_bytes()?));
                result["welcome"] = json!(b64(commit
                    .welcome_messages
                    .first()
                    .context("mls_rejected")?
                    .to_bytes()?));
            }
            "remove" => {
                let indices = if let Some(indices) = v["indices"].as_array() {
                    indices
                        .iter()
                        .map(|i| i.as_u64().context("invalid_request"))
                        .collect::<Result<Vec<_>>>()?
                } else {
                    vec![v["index"].as_u64().context("invalid_request")?]
                };
                ensure!(
                    !indices.is_empty()
                        && indices.len() <= 100
                        && indices.iter().all(|i| *i <= u32::MAX as u64),
                    "invalid_request"
                );
                let mut builder = group.commit_builder();
                for index in indices {
                    builder = builder.remove_member(index as u32)?;
                }
                let commit = builder.build()?;
                group.apply_pending_commit()?;
                result["message"] = json!(b64(commit.commit_message.to_bytes()?));
            }
            "update" => {
                let commit = group.commit_builder().build()?;
                group.apply_pending_commit()?;
                result["message"] = json!(b64(commit.commit_message.to_bytes()?));
            }
            "send" => {
                result["message"] = json!(b64(group
                    .encrypt_application_message(&bytes(v, "plaintext")?, Default::default())?
                    .to_bytes()?));
            }
            "receive" => {
                let data = bytes(v, "message")?;
                ensure!(data.len() <= 256 * 1024, "input_too_large");
                match group.process_incoming_message(mls_rs::MlsMessage::from_bytes(&data)?)? {
                    mls_rs::group::ReceivedMessage::ApplicationMessage(m) => {
                        result["plaintext"] = json!(b64(m.data()))
                    }
                    mls_rs::group::ReceivedMessage::Commit(_) => (),
                    _ => bail!("mls_rejected"),
                }
            }
            "export" => {
                result["key"] = json!(b64(group
                    .export_secret(
                        b"socialhub/archive/v1",
                        string(v, "context")?.as_bytes(),
                        32
                    )?
                    .as_bytes()));
            }
            _ => bail!("invalid_request"),
        }
        result["members"]=json!(group.roster().members_iter().map(|m|json!({"index":m.index(),"identity":String::from_utf8_lossy(m.signing_identity.credential.as_basic().unwrap().identifier()).to_string()})).collect::<Vec<_>>());
        result["epoch"] = json!(group.current_epoch());
        result["suite"] = json!("mls-rs");
        group.write_to_storage()?;
        Some(group.group_id().to_vec())
    };
    result["state"] = serde_json::to_value(RsState {
        v: 1,
        identity,
        secret,
        key_packages: kpstore.key_packages(),
        groups: store
            .0
            .lock()
            .unwrap()
            .iter()
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect(),
        group_id: id,
    })?;
    Ok(result)
}
/// The key packages of an `add`: `key_package`, or up to 200 in `key_packages`.
fn packages(v: &Value) -> Result<Vec<Vec<u8>>> {
    match v["key_packages"].as_array() {
        Some(list) => {
            ensure!(!list.is_empty() && list.len() <= 200, "invalid_request");
            list.iter().map(|p| bytes(&json!({"p":p}), "p")).collect()
        }
        None => Ok(vec![bytes(v, "key_package")?]),
    }
}
pub fn request(v: &Value) -> Result<Value> {
    match string(v, "adapter")? {
        "openmls" => open_request(v, CLASSICAL_SUITE).map_err(|_| anyhow::anyhow!("mls_rejected")),
        "openmls-pq" => open_request(v, PQ_SUITE).map_err(|_| anyhow::anyhow!("mls_rejected")),
        "mls-rs" => rs_request(v).map_err(|_| anyhow::anyhow!("mls_rejected")),
        _ => bail!("invalid_request"),
    }
}

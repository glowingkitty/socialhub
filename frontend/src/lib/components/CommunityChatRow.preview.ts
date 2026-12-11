import { createElement } from "react";
import ChatListItem from "./ChatListItem";

const channels = ["Woodworking", "Sewing"].map((title, index) => createElement(ChatListItem, {
  key: title,
  conversation: {
    id: title, title, personIds: [], unread: index, messages: [],
    group: { name: title, admins: ["me"], creatorId: "me" },
  },
  onOpen: () => window.dispatchEvent(new CustomEvent("preview-open-chat", { detail: title })),
}));
const closed = { title: "Workshop Collective", unread: 1, children: channels };
export default closed;
export const variants = { expanded: { ...closed, initialExpanded: true } };

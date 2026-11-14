import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./SocialContactDetail.css";
import Icon from "./Icon";
import type { Person } from "#lib/types";
interface Props {
  person: Person;
  onBack: () => void;
  onMessage: () => void;
}
export default function SocialContactDetail(props: Props) {
  useStore();
  const { person, onBack, onMessage } = props;
  let channelRef = useLocalValue("");
  const methods = [
    {
      name: "Phone",
      asset: "/figma/profile-share-group49.svg",
      value: "+49 30 5550 0182",
    },
    {
      name: "Signal",
      asset: "/figma/profile-share-group50.svg",
      value: "marco.demo",
    },
    {
      name: "Instagram",
      asset: "/figma/profile-share-group51.svg",
      value: "marco.makes.demo",
    },
  ];
  return (
    <>
      <section
        aria-label={"Imported sample contact"}
        data-node-id={"199:3158"}
        className={["social-contact"].filter(Boolean).join(" ")}
        data-component="SocialContactDetail"
      >
        <div
          aria-hidden={"true"}
          className={["contact-arc"].filter(Boolean).join(" ")}
          data-component="SocialContactDetail"
        ></div>
        <button
          onClick={onBack}
          className={["back"].filter(Boolean).join(" ")}
          data-component="SocialContactDetail"
        >
          <Icon name={"profileBack"}></Icon>People
        </button>
        <img
          src={person.avatar}
          alt={person.name}
          className={["portrait"].filter(Boolean).join(" ")}
          data-component="SocialContactDetail"
        />
        <h1 data-component="SocialContactDetail">
          {person.name.split(" ")[0]}
        </h1>
        <button
          onClick={onMessage}
          className={["message"].filter(Boolean).join(" ")}
          data-component="SocialContactDetail"
        >
          Message
        </button>
        <h2 data-component="SocialContactDetail">About me</h2>
        <div
          data-node-id={"198:3131"}
          className={["about-contact"].filter(Boolean).join(" ")}
          data-component="SocialContactDetail"
        >
          <h3 data-component="SocialContactDetail">Contact:</h3>
          <div
            className={["channels"].filter(Boolean).join(" ")}
            data-component="SocialContactDetail"
          >
            {methods.map((method, index) => (
              <Fragment key={index}>
                <button
                  aria-label={`Show sample ${method.name}`}
                  aria-expanded={channelRef.current === method.name}
                  onClick={() =>
                    (channelRef.current =
                      channelRef.current === method.name ? "" : method.name)
                  }
                  data-component="SocialContactDetail"
                >
                  <img
                    src={method.asset}
                    alt={""}
                    data-component="SocialContactDetail"
                  />
                </button>
              </Fragment>
            ))}
          </div>
          {channelRef.current ? (
            <>
              <p
                role={"status"}
                className={["channel-value"].filter(Boolean).join(" ")}
                data-component="SocialContactDetail"
              >
                Sample {channelRef.current}:{" "}
                {
                  methods.find((method) => method.name === channelRef.current)
                    ?.value
                }
              </p>
            </>
          ) : null}
          <h3
            className={["lives-title"].filter(Boolean).join(" ")}
            data-component="SocialContactDetail"
          >
            Lives in:
          </h3>
          <div
            role={"img"}
            aria-label={"Illustrative map of Berlin"}
            className={["place-map home-map"].filter(Boolean).join(" ")}
            data-component="SocialContactDetail"
          >
            <span
              aria-hidden={"true"}
              className={["park"].filter(Boolean).join(" ")}
              data-component="SocialContactDetail"
            ></span>
            <img
              src={"/figma/contact-form-group41.svg"}
              alt={""}
              data-component="SocialContactDetail"
            />
            <span
              className={["map-label"].filter(Boolean).join(" ")}
              data-component="SocialContactDetail"
            >
              Berlin
            </span>
            <small data-component="SocialContactDetail">Illustrative map</small>
          </div>
          <h3
            className={["met-title"].filter(Boolean).join(" ")}
            data-component="SocialContactDetail"
          >
            Where you met:
          </h3>
          <div
            role={"img"}
            aria-label={"Illustrative map of xHain Hack and makespace"}
            className={["place-map met-map"].filter(Boolean).join(" ")}
            data-component="SocialContactDetail"
          >
            <span
              aria-hidden={"true"}
              className={["park"].filter(Boolean).join(" ")}
              data-component="SocialContactDetail"
            ></span>
            <img
              src={"/figma/contact-form-group41.svg"}
              alt={""}
              data-component="SocialContactDetail"
            />
            <span
              className={["map-label"].filter(Boolean).join(" ")}
              data-component="SocialContactDetail"
            >
              xHain Hack & makespace
            </span>
            <small data-component="SocialContactDetail">Illustrative map</small>
          </div>
          <p
            className={["demo-note"].filter(Boolean).join(" ")}
            data-component="SocialContactDetail"
          >
            Sample social contact · details stay in this browser.
          </p>
        </div>
      </section>
    </>
  );
}

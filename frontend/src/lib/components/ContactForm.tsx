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
import "./ContactForm.css";
import Icon from "./Icon";
interface Contact {
  name: string;
  email: string;
  phone: string;
  notes: string;
}
interface Props {
  onSave: (contact: Contact) => void;
  onCancel: () => void;
}
export default function ContactForm(props: Props) {
  useStore();
  const { onSave, onCancel } = props;
  let nameRef = useLocalValue(""),
    cityRef = useLocalValue(""),
    phoneRef = useLocalValue(""),
    emailRef = useLocalValue(""),
    metRef = useLocalValue(""),
    signalRef = useLocalValue(""),
    whatsappRef = useLocalValue(""),
    notesRef = useLocalValue("");
  let photoRef = useLocalValue(""),
    errorRef = useLocalValue("");
  function choosePhoto(event: ChangeEvent<HTMLInputElement>) {
    const file = (event.currentTarget as HTMLInputElement).files?.[0];
    if (!file) return;
    if (!file.type.startsWith("image/")) {
      errorRef.current = "Please choose an image file.";
      return;
    }
    if (file.size > 8 * 1024 * 1024) {
      errorRef.current = "Please choose a photo smaller than 8 MB.";
      return;
    }
    if (photoRef.current) URL.revokeObjectURL(photoRef.current);
    photoRef.current = URL.createObjectURL(file);
    errorRef.current = "";
  }
  useEffect(
    () => () => {
      if (photoRef.current) URL.revokeObjectURL(photoRef.current);
    },
    [],
  );
  function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (!nameRef.current.trim()) {
      errorRef.current = "Please enter a name for your contact.";
      return;
    }
    if (
      emailRef.current.trim() &&
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(emailRef.current.trim())
    ) {
      errorRef.current = "Please enter a valid email address.";
      return;
    }
    errorRef.current = "";
    const details = [
      cityRef.current.trim() && `Home city: ${cityRef.current.trim()}`,
      metRef.current.trim() && `Met at: ${metRef.current.trim()}`,
      signalRef.current.trim() && `Signal: ${signalRef.current.trim()}`,
      whatsappRef.current.trim() && `WhatsApp: ${whatsappRef.current.trim()}`,
      notesRef.current.trim(),
    ]
      .filter(Boolean)
      .join("\n");
    onSave({
      name: nameRef.current.trim(),
      email: emailRef.current.trim(),
      phone: phoneRef.current.trim(),
      notes: details,
    });
  }
  return (
    <>
      <section
        aria-labelledby={"contact-form-title"}
        className={["contact-form"].filter(Boolean).join(" ")}
        data-component="ContactForm"
      >
        <div
          aria-hidden={"true"}
          className={["top-circle"].filter(Boolean).join(" ")}
          data-component="ContactForm"
        ></div>
        <h1
          id={"contact-form-title"}
          className={["sr-only"].filter(Boolean).join(" ")}
          data-component="ContactForm"
        >
          Enter a contact
        </h1>
        <button
          onClick={onCancel}
          className={["cancel"].filter(Boolean).join(" ")}
          data-component="ContactForm"
        >
          Cancel
        </button>
        <form onSubmit={submit} noValidate={true} data-component="ContactForm">
          <label
            className={["photo-picker"].filter(Boolean).join(" ")}
            data-component="ContactForm"
          >
            <input
              type={"file"}
              accept={"image/*"}
              capture={"user"}
              onChange={choosePhoto}
              aria-label={"Choose contact photo"}
              className={["sr-only"].filter(Boolean).join(" ")}
              data-component="ContactForm"
            />
            <span
              className={["photo-circle"].filter(Boolean).join(" ")}
              data-component="ContactForm"
            >
              {photoRef.current ? (
                <>
                  <img
                    src={photoRef.current}
                    alt={"Selected contact"}
                    className={["selected-photo"].filter(Boolean).join(" ")}
                    data-component="ContactForm"
                  />
                </>
              ) : (
                <>
                  {" "}
                  <span
                    className={["camera"].filter(Boolean).join(" ")}
                    data-component="ContactForm"
                  >
                    <Icon name={"camera"}></Icon>
                  </span>
                  <span data-component="ContactForm">Capture selfie</span>
                </>
              )}
            </span>
          </label>
          <div
            className={["scroll-fields"].filter(Boolean).join(" ")}
            data-component="ContactForm"
          >
            <div
              className={["fields"].filter(Boolean).join(" ")}
              data-component="ContactForm"
            >
              <label data-component="ContactForm">
                <span
                  className={["sr-only"].filter(Boolean).join(" ")}
                  data-component="ContactForm"
                >
                  Name required
                </span>
                <input
                  autoComplete={"name"}
                  placeholder={"Name"}
                  required={true}
                  aria-invalid={!!errorRef.current && !nameRef.current.trim()}
                  value={nameRef.current}
                  onInput={(event) => {
                    nameRef.current = event.currentTarget.value;
                    (() => (errorRef.current = ""))();
                  }}
                  data-component="ContactForm"
                />
              </label>
              <label data-component="ContactForm">
                <span
                  className={["sr-only"].filter(Boolean).join(" ")}
                  data-component="ContactForm"
                >
                  Home cities
                </span>
                <input
                  autoComplete={"address-level2"}
                  placeholder={"Home cities"}
                  value={cityRef.current}
                  onInput={(event) => {
                    cityRef.current = event.currentTarget.value;
                  }}
                  data-component="ContactForm"
                />
              </label>
              <label
                className={["phone-field"].filter(Boolean).join(" ")}
                data-component="ContactForm"
              >
                <span
                  className={["sr-only"].filter(Boolean).join(" ")}
                  data-component="ContactForm"
                >
                  Phone number
                </span>
                <input
                  type={"tel"}
                  autoComplete={"tel"}
                  placeholder={"Phone number"}
                  value={phoneRef.current}
                  onInput={(event) => {
                    phoneRef.current = event.currentTarget.value;
                  }}
                  data-component="ContactForm"
                />
              </label>
              <label
                className={["meeting"].filter(Boolean).join(" ")}
                data-component="ContactForm"
              >
                <span
                  className={["meeting-title"].filter(Boolean).join(" ")}
                  data-component="ContactForm"
                >
                  Where did you meet?
                </span>
                <span
                  className={["meeting-map"].filter(Boolean).join(" ")}
                  data-component="ContactForm"
                >
                  <span
                    aria-hidden={"true"}
                    className={["park"].filter(Boolean).join(" ")}
                    data-component="ContactForm"
                  ></span>
                  <img
                    src={"/figma/contact-form-group41.svg"}
                    alt={""}
                    className={["map-pin"].filter(Boolean).join(" ")}
                    data-component="ContactForm"
                  />
                  <input
                    aria-label={"Meeting place"}
                    placeholder={"xHain Hack & makespace"}
                    value={metRef.current}
                    onInput={(event) => {
                      metRef.current = event.currentTarget.value;
                    }}
                    data-component="ContactForm"
                  />
                  <small data-component="ContactForm">Illustrative map</small>
                </span>
              </label>
              <label data-component="ContactForm">
                <span
                  className={["sr-only"].filter(Boolean).join(" ")}
                  data-component="ContactForm"
                >
                  Signal username or phone
                </span>
                <input
                  placeholder={"Signal username or phone"}
                  value={signalRef.current}
                  onInput={(event) => {
                    signalRef.current = event.currentTarget.value;
                  }}
                  data-component="ContactForm"
                />
              </label>
              <label data-component="ContactForm">
                <span
                  className={["sr-only"].filter(Boolean).join(" ")}
                  data-component="ContactForm"
                >
                  Whatsapp number
                </span>
                <input
                  type={"tel"}
                  placeholder={"Whatsapp number"}
                  value={whatsappRef.current}
                  onInput={(event) => {
                    whatsappRef.current = event.currentTarget.value;
                  }}
                  data-component="ContactForm"
                />
              </label>
              <details
                className={["extra"].filter(Boolean).join(" ")}
                data-component="ContactForm"
              >
                <summary data-component="ContactForm">
                  More contact details
                </summary>
                <label data-component="ContactForm">
                  Email
                  <input
                    type={"email"}
                    autoComplete={"email"}
                    placeholder={"Email"}
                    value={emailRef.current}
                    onInput={(event) => {
                      emailRef.current = event.currentTarget.value;
                      (() => (errorRef.current = ""))();
                    }}
                    data-component="ContactForm"
                  />
                </label>
                <label data-component="ContactForm">
                  A note for next time
                  <textarea
                    placeholder={"What did you talk about?"}
                    rows={3}
                    value={notesRef.current}
                    onInput={(event) => {
                      notesRef.current = event.currentTarget.value;
                    }}
                    data-component="ContactForm"
                  ></textarea>
                </label>
                <p data-component="ContactForm">
                  Saved only in this browser demo. Your selected photo stays in
                  this preview.
                </p>
              </details>
            </div>
          </div>
          {errorRef.current ? (
            <>
              <p
                role={"alert"}
                className={["form-error"].filter(Boolean).join(" ")}
                data-component="ContactForm"
              >
                {errorRef.current}
              </p>
            </>
          ) : null}
          <div
            className={["save-area"].filter(Boolean).join(" ")}
            data-component="ContactForm"
          >
            <button
              type={"submit"}
              aria-label={"Save contact"}
              className={["save"].filter(Boolean).join(" ")}
              data-component="ContactForm"
            >
              Save
            </button>
          </div>
        </form>
      </section>
    </>
  );
}

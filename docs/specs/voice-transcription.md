# On-device transcription (Phase 2, queued)

Owner decision: Marco, 5 Dec 2026 (verified owner message). Starts **after** the Apple voice-message
fix and hold-to-record are shipped. Native Apple apps only; the web never transcribes. This replaces
the "Transcripts" section of [chat-files.md](chat-files.md) once built (receiver on demand → sender
automatically, receiver as fallback).

## Hard requirement
Audio and transcript content never leave the device unencrypted. Any vendor SDK telemetry is
verified (what it sends, when), disabled where possible, documented here, and reported to Marco
**before shipping**; no audio or text may ever be part of it.

## A. Model: Voz by Desert Ant Labs (Marco's choice, 5 Dec 2026, verified owner message)
- Voz (desertant.com): on-device speech recognition, ~10 min of audio in ~2 s on an iPhone, word
  timestamps, 25 languages, ~337 MB (NVIDIA Parakeet TDT 0.6B v3 underneath).
- To do first (Phase 2 step 1): read its docs and model card; verify and document exactly what
  telemetry the SDK sends (and when), disable it where possible, and make sure audio and transcript
  content can never leave the device; check the licence for a commercial app. **Report to Marco
  before shipping.**
- Marco's clarification (5 Dec 2026, verified owner message): **implement and test Voz without
  waiting for approval.** Free use up to a number of users with fees beyond that is fine. Basic
  device telemetry (usage counts, device/model info, errors) is acceptable. Hard lines only: no
  audio, no transcript text and nothing derived from the content ever leaves the device, and the
  app's privacy promise stays intact. Write the findings (licence and pricing terms, exactly what
  the telemetry sends, how it was verified that no content leaves) into the handover and the
  privacy policy draft. Stop and ask only if it is fundamentally broken: the SDK sends audio or
  text off the device, the licence forbids this use outright, or it can't run on the supported
  devices. Then say why and fall back to a Whisper-class model with the same automatic background
  download.
- Open point to note in the handover (not a stop): the planned AGPL-3.0 licence of SocialHub and a
  proprietary SDK; record how it is linked and what that means for going public.
- Known from the evaluation in chat-files.md (30 Nov 2026), to re-check against the current terms
  and raise with Marco: the Desert Ant Labs Source-Available License 1.2 is not open source and
  conflicts with the planned AGPL-3.0; production needs an API key; every model load runs a
  network licence check (install id, app id, no opt-out); fully offline use needs a separate
  custom licence.

## B. Delivery
App Store app stays small. The model downloads automatically right after install with Apple
Background Assets: no prompt, no user action, also on mobile data. Only while downloading, a small
"Transcription model downloading" with a progress bar where a transcript would appear.

## C. Voice messages
- The **sender's** native device transcribes right after recording and sends the transcript
  end-to-end encrypted inside the same message as the audio. No editing step.
- Bubble: waveform, duration, transcript below (first lines, tap to expand).
- The receiver's native device transcribes only as a fallback when a transcript is missing.
- Web: no transcription; under a voice message without a transcript, small text such as
  "Open the app to transcribe".

## D. Calls (voice and video, native only, local processing)
Marco's correction of 5 Dec 2026 (verified owner message) replaces the first version of this part.

- A "Transcribe" toggle in the call controls.
- When one participant turns it on, every other participant gets a small inline prompt: "Allow this
  call to be transcribed on device?" with Allow and Decline. Transcription starts only once **all**
  participants have allowed it; if anyone declines, it doesn't start.
- The device of the person who turned it on does the transcribing.
- While active, the toggle shows as active with a subtle glow for everyone: a constant reminder that
  the call is being transcribed and stored.
- **Any** participant can tap the toggle to stop it. It stops at that moment and everything
  transcribed so far is **kept**, so people can transcribe sections and talk off the record without
  ending the call. Turning it on again asks everyone again; each part is saved as its own section.
- Anyone who joins mid-call must allow it first, or transcription pauses.
- After the call, the transcript sections are synced end-to-end encrypted into the chat for all
  participants, and they can be deleted.
- No AI summaries yet.
- Consent texts go into the legal docs, flagged for a lawyer's review (German §201 StGB, GDPR).

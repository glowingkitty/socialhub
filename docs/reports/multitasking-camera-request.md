# Multitasking camera access: request text (only if Apple asks)

Status (11 Dec 2026): **nothing to request now.** Since iOS 18, an app built with the iOS 18 SDK
that declares the `voip` background mode can set `AVCaptureSession.isMultitaskingCameraAccessEnabled`
without the `com.apple.developer.avfoundation.multitasking-camera-access` entitlement. SocialHub's
minimum is iOS 18 and it declares `voip`, so its video calls keep the own camera running in Picture
in Picture (docs/specs/calls.md "The system call screen"). Where the capture session reports no
support, the app pauses the camera in the background as before (graceful fallback).

If App Review or a future SDK asks for the entitlement anyway, Marco can paste this into Apple's
request form (developer.apple.com → Contact → Multitasking Camera Access Entitlement):

> **App**: SocialHub (bundle id `dev.socialhub.app`), iPhone and iPad.
>
> **What the app does**: SocialHub is a messenger with end-to-end encrypted one-to-one and group
> voice and video calls (WebRTC, frames additionally encrypted end to end). Calls use CallKit and
> PushKit VoIP pushes.
>
> **Why multitasking camera access is needed**: when a person leaves the app during a video call,
> the call continues in a Picture in Picture window (`AVPictureInPictureController` with
> `AVPictureInPictureVideoCallViewController`), like FaceTime. Without camera access while
> multitasking, the other people in the call see a frozen picture or the avatar as soon as the
> person checks a message or a map during the call.
>
> **How it is used**: the camera runs only while the person's camera is on in an active call and
> the call's Picture in Picture window is showing. It stops when the call ends, when the person
> turns the camera off, or when the window is closed. Nothing is recorded or stored; frames go
> only to the people in the call, end-to-end encrypted. The system's green camera indicator stays
> visible throughout.

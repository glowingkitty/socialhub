import { useEffect, useRef, useState, type RefObject } from "react";
import { motionSettled } from "./motion";
import { cameraProblem, loadQrDecoder, openRearCamera, scanVideo, type CameraProblem } from "./qr-scanner";

export type QrCameraState = "off" | "starting" | "live" | CameraProblem | "decoder";

/**
 * The rear camera in `video`, reading QR codes while `active`; released as soon as it isn't, or
 * when `onCode` accepts a code by returning true. A new `attempt` asks for the camera again.
 */
export function useQrCamera(video: RefObject<HTMLVideoElement | null>, active: boolean, attempt: number, onCode: (text: string) => boolean): QrCameraState {
  const [state, setState] = useState<QrCameraState>("off");
  const accept = useRef(onCode);
  accept.current = onCode;
  useEffect(() => {
    if (!active) return;
    const abort = new AbortController();
    let stream: MediaStream | null = null;
    setState("starting");
    void (async () => {
      try {
        const decoding = loadQrDecoder().catch(() => null);
        await motionSettled(video.current);
        if (abort.signal.aborted) return;
        const [media, decoder] = await Promise.all([openRearCamera(), decoding]);
        stream = media;
        if (abort.signal.aborted) return media.getTracks().forEach((track) => track.stop());
        if (!decoder) {
          media.getTracks().forEach((track) => track.stop());
          return setState("decoder");
        }
        const element = video.current!;
        element.srcObject = media;
        await element.play().catch(() => undefined);
        if (abort.signal.aborted) return;
        setState("live");
        scanVideo(element, decoder, (text) => { if (accept.current(text)) abort.abort(); }, abort.signal);
      } catch (error) {
        if (abort.signal.aborted) return;
        const name = (error as { name?: string })?.name;
        setState(name === "InsecureContext" ? "insecure" : name === "Unsupported" ? "unsupported" : cameraProblem(error));
      }
    })();
    return () => {
      abort.abort();
      stream?.getTracks().forEach((track) => track.stop());
      if (video.current) video.current.srcObject = null;
      setState("off");
    };
  }, [active, attempt]);
  return state;
}

import { useState } from "react";
import { Camera } from "lucide-react";
import type { PhotoDraft } from "../../types";
import { NO_LABEL_READING, analyzePhotos, usePhotoInput } from "../log/PhotoPicker";
import { Notice, errorMsg, type Msg } from "../ui/Notice";
import { secondaryButton } from "../ui/styles";

// My Foods › New food › Photo (2026-12-14): a photo of the nutrition label (US or UK) is read by the photo AI and
// handed back as a draft to fill the form. Nothing is saved until Save. A phone's browser offers the camera or library.
export default function NewFoodPhoto({ onDraft }: { onDraft: (d: PhotoDraft) => void }) {
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<Msg>(null);
  const read = async (file: File) => {
    setBusy(true);
    setMsg(null);
    try {
      const r = await analyzePhotos([file], "label");
      if (r.draft) onDraft(r.draft);
      else if (!r.labelReading) setMsg({ ok: false, text: NO_LABEL_READING });
      else setMsg({ ok: false, text: r.errors[0]?.message ?? "No nutrition label was found in that photo" });
    } catch (e) {
      setMsg(errorMsg(e));
    } finally {
      setBusy(false);
    }
  };
  const { open, input } = usePhotoInput((f) => void read(f));
  return (
    <div className="flex flex-col gap-2">
      {input}
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" onClick={open} disabled={busy} className={`${secondaryButton} inline-flex items-center gap-2`}>
          <Camera size={16} aria-hidden /> Photo
        </button>
        <p className="text-sm text-subtle">{busy ? "Reading the label…" : "Fill this in from a photo of the nutrition label"}</p>
      </div>
      <Notice msg={msg} />
    </div>
  );
}

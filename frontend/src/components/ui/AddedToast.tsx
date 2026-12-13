import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { Check } from "lucide-react";
import { ADDED_TOAST_MS, onAdded, onRetracted } from "../../added";
import { useWindowHost } from "../CombinedNote";

const FADE_MS = 200;

// "✓ Added to Breakfast" after any add (2026-12-01); gone at once if that add is taken back (2026-12-13). A new add replaces the one showing and restarts its time.
// Inside an open sheet when there is one, so screen readers in that window hear it (as CombinedNote does).
export default function AddedToast() {
  const [shown, setShown] = useState<{ text: string; n: number; token: number } | null>(null);
  const [visible, setVisible] = useState(false);
  useEffect(() => onAdded((text, token) => setShown((s) => ({ text, token, n: (s?.n ?? 0) + 1 }))), []);
  // An add the server then refused (a + says Added as it's clicked): its pill goes at once
  useEffect(() => onRetracted((token) => setShown((s) => (s?.token === token ? null : s))), []);
  useEffect(() => {
    if (!shown) return;
    setVisible(true);
    const fade = setTimeout(() => setVisible(false), ADDED_TOAST_MS);
    const gone = setTimeout(() => setShown(null), ADDED_TOAST_MS + FADE_MS);
    return () => {
      clearTimeout(fade);
      clearTimeout(gone);
    };
  }, [shown]);
  const host = useWindowHost(!!shown);
  if (!shown) return null;
  const pill = (
    <div role="status" className="pointer-events-none fixed inset-x-0 bottom-24 z-[60] flex justify-center px-3 lg:bottom-6">
      <div
        className={`flex items-center gap-2 rounded-full bg-ink px-4 py-2.5 text-sm font-semibold text-page shadow-lg shadow-black/40 transition-opacity duration-200 ${visible ? "opacity-100" : "opacity-0"}`}
      >
        <Check aria-hidden="true" className="size-4 text-success" strokeWidth={3} />
        {shown.text}
      </div>
    </div>
  );
  return host ? createPortal(pill, host) : pill;
}

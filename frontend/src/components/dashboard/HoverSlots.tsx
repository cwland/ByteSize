import { useState, type CSSProperties, type ReactNode } from "react";

// The hover/focus overlay the chart widgets share (WeekBars, Eating vs the scale, Your shot cycle): one empty button
// per slot, laid over the chart (put it inside a `relative` box), each named with its figures. Hovering or focusing
// one shows a tooltip. `className` / `style` place the row (default: the whole box); `tooltip` defaults to the name.
type Props = { count: number; name: (i: number) => string; tooltip?: (i: number) => ReactNode; className?: string; style?: CSSProperties };

export default function HoverSlots({ count, name, tooltip, className = "absolute inset-0 flex", style }: Props) {
  const [shown, setShown] = useState<number | null>(null);
  return (
    <>
      <div className={className} style={style}>
        {Array.from({ length: count }, (_, i) => (
          <button
            key={i}
            type="button"
            aria-label={name(i)}
            title={name(i)}
            onMouseEnter={() => setShown(i)}
            onMouseLeave={() => setShown(null)}
            onFocus={() => setShown(i)}
            onBlur={() => setShown(null)}
            className="flex-1 rounded-md focus-visible:outline-2 focus-visible:outline-action"
          />
        ))}
      </div>
      {shown !== null && shown < count && (
        <div role="tooltip" className="pointer-events-none absolute left-1/2 top-0 -translate-x-1/2 rounded-lg bg-pressed px-3 py-1.5 text-xs shadow">
          {tooltip ? tooltip(shown) : name(shown)}
        </div>
      )}
    </>
  );
}

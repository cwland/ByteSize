import { formatDayRange } from "../../dateFormat";
import { useSettingsMe } from "../../day";
import { addDays } from "../../selectedDay";
import { useSession } from "../../session";
import { formatWeight } from "../../units";
import { useWeight } from "../../weight";
import { Notice } from "../ui/Notice";
import WeightChart from "../weight/WeightChart";
import type { WidgetProps } from "./widgets";

// "Weight trend" (0.28.0 chart widgets): the last 16 weeks of weigh-ins with the smoothed trend and the goal line,
// and the estimated goal date as a range. The chart is the Goals page's; the words use the person's units.
const WEEKS = 16;
export default function WeightTrend({ day }: WidgetProps) {
  const { user } = useSession();
  const { dateFormat } = useSettingsMe();
  const from = addDays(day, -7 * WEEKS);
  const { data, error } = useWeight(from);
  const units = user.units;
  const points = data ? data.weighIns.filter((p) => p.day >= from && p.day <= day) : [];
  const latest = points[points.length - 1];
  const enough = points.length >= 2;
  const lost = data ? (data.lostKg ?? (enough ? points[0].weightKg - latest.weightKg : null)) : null;
  const g = data?.goalDate;
  return (
    <section aria-label="Weight trend" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Weight trend</h2>
        <span className="text-sm text-subtle">{WEEKS} weeks</span>
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {data &&
        (enough ? (
          <>
            <div className="flex flex-col gap-0.5">
              <div className="flex flex-wrap items-baseline gap-x-2">
                <span className="text-2xl font-bold tabular">{formatWeight(latest.weightKg, units)}</span>
                {lost !== null && lost !== 0 && (
                  <span className={`text-sm ${lost > 0 ? "text-success" : "text-subtle"}`}>{`${lost > 0 ? "↓" : "↑"} ${formatWeight(Math.abs(lost), units)} since start`}</span>
                )}
              </div>
              <span className="text-sm text-subtle">Trend {formatWeight(latest.trendKg, units)}</span>
            </div>
            <WeightChart weighIns={points} goalKg={data.goalKg} units={units} from={from} to={day} />
            {g?.status === "ok" && (
              // a year of 0000 is never "this year", so the range always says its year
              <p className="border-t border-line pt-3 text-sm text-subtle">
                {`Est. goal date ${formatDayRange(g.earliest, g.latest, dateFormat, "0000-01-01")}`}
              </p>
            )}
          </>
        ) : (
          <p className="text-subtle">Log a few weigh-ins to see your trend</p>
        ))}
    </section>
  );
}

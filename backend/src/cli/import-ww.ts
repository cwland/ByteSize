// Food log history from a Weight Watchers export (raw my-day + food details JSON) into one account.
//   npm run import-ww -- --file /data/ww-export.json --user <username> --to 2026-11-20 --dry-run
//   npm run import-ww -- --file /data/ww-export.json --user <username> --to 2026-11-20
//   docker compose exec -u node bytesize npm run import-ww -- ...
// Entries only (no weigh-ins, no foods). Refuses days the account already logged food on, and a second
// import of the same days unless --replace. Undo: delete that account's log_entries where source = 'import'.
import "dotenv/config";
import { readFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
import { createDb } from "../db/index.js";
import { runMigrations } from "../db/migrate.js";
import { importWw, parseWwArgs, type WwExport } from "../lib/wwImport.js";

async function main() {
  if (!process.env.DATABASE_URL) {
    console.error("DATABASE_URL is not set");
    process.exit(1);
  }
  let args: ReturnType<typeof parseWwArgs>;
  let data: WwExport;
  try {
    args = parseWwArgs(process.argv.slice(2));
    data = JSON.parse(readFileSync(args.file, "utf8")) as WwExport;
  } catch (err) {
    console.error((err as Error).message);
    process.exit(1);
  }
  const { db, pool } = createDb(process.env.DATABASE_URL);
  try {
    await runMigrations(db);
    const r = await importWw(db, data, args);
    const what = args.dryRun ? `Dry run: would add ${r.wouldWrite}` : `Added ${r.written}`;
    console.log(`${what} entries over ${r.days} days (${r.from} to ${r.to}) to ${r.username}, ${r.calories} kcal in all.`);
    if (r.removed) console.log(`${args.dryRun ? "Would replace" : "Replaced"} ${r.removed} earlier imported entries.`);
  } catch (err) {
    console.error((err as Error).message);
    process.exitCode = 1;
  } finally {
    await pool.end();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();

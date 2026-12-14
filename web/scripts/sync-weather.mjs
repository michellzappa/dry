import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const webRoot = path.resolve(__dirname, "..");
const outPath = path.join(webRoot, "data/amsterdam-weather.json");

const START_DATE = "2024-03-01";
const today = new Date().toISOString().slice(0, 10);
const endDate = process.env.WEATHER_END_DATE || today;

const url = new URL("https://archive-api.open-meteo.com/v1/archive");
url.searchParams.set("latitude", "52.3676");
url.searchParams.set("longitude", "4.9041");
url.searchParams.set("start_date", START_DATE);
url.searchParams.set("end_date", endDate);
url.searchParams.set("daily", "precipitation_sum,precipitation_hours");
url.searchParams.set("timezone", "Europe/Amsterdam");

const res = await fetch(url);
if (!res.ok) {
  console.error(`Open-Meteo request failed: HTTP ${res.status}`);
  process.exit(1);
}

const payload = await res.json();
const times = payload?.daily?.time;
const precips = payload?.daily?.precipitation_sum;
const hours = payload?.daily?.precipitation_hours;

if (!Array.isArray(times) || !Array.isArray(precips)) {
  console.error("Unexpected Open-Meteo response shape.");
  process.exit(1);
}

const days = {};
for (let i = 0; i < times.length; i += 1) {
  const day = times[i];
  const mm = precips[i];
  const hrs = Array.isArray(hours) ? hours[i] : null;
  if (typeof day !== "string" || typeof mm !== "number" || !Number.isFinite(mm)) {
    continue;
  }
  days[day] = {
    mm: Math.round(mm * 10) / 10,
    hours: typeof hrs === "number" && Number.isFinite(hrs) ? Math.round(hrs) : 0,
  };
}

const output = {
  source: "Open-Meteo ERA5 / KNMI (52.3676N, 4.9041E)",
  updatedAt: today,
  startDate: START_DATE,
  endDate,
  days,
};

fs.mkdirSync(path.dirname(outPath), { recursive: true });
fs.writeFileSync(outPath, JSON.stringify(output) + "\n");
console.log(`Wrote ${Object.keys(days).length} days of Amsterdam weather to ${outPath}`);

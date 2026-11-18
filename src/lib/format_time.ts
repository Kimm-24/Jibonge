// src/lib/format_time.ts
const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTHS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
];

const startOfDay = (d: Date) =>
  new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();

const pad = (n: number) => String(n).padStart(2, "0");

// Inbox timestamp: time today, "Yesterday", a weekday for the past week,
// then "08 Oct" (with the year if it's from a different year).
export const formatInboxTime = (iso: string | null, now: Date = new Date()) => {
  if (!iso) return "";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return "";

  // Round to absorb daylight-saving shifts
  const days = Math.round((startOfDay(now) - startOfDay(date)) / 86400000);

  if (days <= 0) return `${pad(date.getHours())}:${pad(date.getMinutes())}`;
  if (days === 1) return "Yesterday";
  if (days < 7) return WEEKDAYS[date.getDay()];

  const short = `${pad(date.getDate())} ${MONTHS[date.getMonth()]}`;
  return date.getFullYear() === now.getFullYear()
    ? short
    : `${short} ${date.getFullYear()}`;
};

// Same calendar minute? Messages in the same minute can share one timestamp.
export const sameMinute = (a: string, b: string) =>
  Math.floor(Date.parse(a) / 60000) === Math.floor(Date.parse(b) / 60000);

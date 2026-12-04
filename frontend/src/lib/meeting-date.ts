const dateOnly = /^\d{4}-\d{2}-\d{2}$/;

function meetingDate(value?: string) {
  if (!value) return undefined;
  const result = new Date(dateOnly.test(value) ? `${value}T00:00:00` : value);
  return Number.isNaN(result.getTime()) ? undefined : result;
}

function calendarDay(date: Date) {
  return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86_400_000;
}

export function meetingSummary(place: { name: string; date?: string }, now = new Date()): string {
  const date = meetingDate(place.date);
  if (!date) return `You met at ${place.name}`;
  const days = calendarDay(now) - calendarDay(date);
  if (days === 0) return `You met today at ${place.name}`;
  if (days === 1) return `You met yesterday at ${place.name}`;
  if (days >= 2 && days < 14) return `You met ${days} days ago at ${place.name}`;
  if (days >= 14 && days < 60) return `You met ${Math.floor(days / 7)} weeks ago at ${place.name}`;
  const month = new Intl.DateTimeFormat("en", { month: "long", year: "numeric" }).format(date);
  return `You met in ${month} at ${place.name}`;
}

export function meetingDetail(value?: string): string {
  const date = meetingDate(value);
  if (!date || !value) return "";
  return new Intl.DateTimeFormat(undefined, {
    dateStyle: "long",
    ...(dateOnly.test(value) ? {} : { timeStyle: "short" }),
  }).format(date);
}

export function localMeetingInput(value?: string): string {
  const date = meetingDate(value);
  if (!date) return "";
  return new Date(date.getTime() - date.getTimezoneOffset() * 60_000).toISOString().slice(0, 16);
}

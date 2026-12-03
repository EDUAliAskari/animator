// The browser features behind data.gleam.

import { Result$Ok, Result$Error } from "./gleam.mjs";

// localStorage can throw: when the browser blocks it for this site, or (on a
// write) when the site is out of space.
export function storageGet(key) {
  try {
    const value = globalThis.localStorage.getItem(key);
    return value === null ? Result$Error(undefined) : Result$Ok(value);
  } catch {
    return Result$Error(undefined);
  }
}

export function storageSet(key, value) {
  try {
    globalThis.localStorage.setItem(key, value);
  } catch (error) {
    console.error(`Couldn't save: ${error.message}`);
  }
}

// Ask the user to name a new drawing; "" (empty string) means they cancelled.
export function promptDrawingName() {
  const name = window.prompt("Name for the new drawing:");
  return name === null ? "" : name.trim();
}

// Nested folder path, e.g. "judo" or "class/week3". "" means cancelled/blank.
export function promptFolderPath() {
  const path = window.prompt(
    'Folder path (nested ok, e.g. "judo" or "class/week3"):',
  );
  if (path === null) return "";
  return path
    .split("/")
    .map((part) => part.trim())
    .filter((part) => part.length > 0)
    .join("/");
}

export function newNoteId() {
  return `note-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
}

// Map a viewport pointer into percentages of the canvas stage box.
export function pointerPercent(clientX, clientY) {
  const el = document.querySelector(".stage");
  if (!el) return [0, 0];
  const r = el.getBoundingClientRect();
  const w = r.width || 1;
  const h = r.height || 1;
  return [((clientX - r.left) / w) * 100, ((clientY - r.top) / h) * 100];
}

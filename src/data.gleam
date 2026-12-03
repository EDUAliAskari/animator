//// The library of saved drawings. A drawing is a name, optional folder path,
//// draw-function source, and journal notes that sit on the canvas.

import examples
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/json
import gleam/list
import gleam/result
import gleam/string

// ── localStorage (data_ffi.mjs) ───────────────────────────────────────────────

/// The string stored in localStorage under key, or an Error if there isn't one.
@external(javascript, "./data_ffi.mjs", "storageGet")
pub fn storage_get(key: String) -> Result(String, Nil)

/// Store value in localStorage under key, replacing anything already there. If that
/// isn't possible, this logs the reason to the browser console.
@external(javascript, "./data_ffi.mjs", "storageSet")
pub fn storage_set(key: String, value: String) -> Nil

// ── Prompts (data_ffi.mjs) ────────────────────────────────────────────────────

/// Prompt the user to name a new drawing; "" (empty string) means they
/// cancelled or left it blank.
@external(javascript, "./data_ffi.mjs", "promptDrawingName")
pub fn prompt_drawing_name() -> String

/// Prompt for a folder path such as "judo" or "judo/drills"; "" cancels.
@external(javascript, "./data_ffi.mjs", "promptFolderPath")
pub fn prompt_folder_path() -> String

/// Fresh id for a note box (browser timestamp + random suffix).
@external(javascript, "./data_ffi.mjs", "newNoteId")
pub fn new_note_id() -> String

/// Convert a client-pixel pointer into percentages of the `.stage` box.
@external(javascript, "./data_ffi.mjs", "pointerPercent")
pub fn pointer_percent(client_x: Float, client_y: Float) -> #(Float, Float)

// ── Notes ─────────────────────────────────────────────────────────────────────

/// A movable text box on the notes layer. x/y/w/h are percentages of the stage.
pub type NoteBox {
  NoteBox(
    id: String,
    x: Float,
    y: Float,
    w: Float,
    h: Float,
    text: String,
    bold: Bool,
    italic: Bool,
  )
}

pub const default_note_w = 28.0

pub const default_note_h = 16.0

/// Grid step in stage-percent units when snap-to-grid is on.
pub const grid_step = 4.0

pub fn snap_coord(value: Float) -> Float {
  int.to_float(float.round(value /. grid_step)) *. grid_step
}

pub fn new_note_at(x: Float, y: Float) -> NoteBox {
  NoteBox(
    id: new_note_id(),
    x:,
    y:,
    w: default_note_w,
    h: default_note_h,
    text: "",
    bold: False,
    italic: False,
  )
}

// ── Library ───────────────────────────────────────────────────────────────────

pub type Drawing {
  Drawing(name: String, source: String, folder: String, notes: List(NoteBox))
}

pub type Library {
  Library(current: String, drawings: List(Drawing))
}

/// localStorage key for the whole library (current name + drawings).
pub const storage_key = "animator-library"

/// Name of the empty starter drawing shipped with every library.
pub const blank_name = "blank"

/// Sentinel `<option>` value that triggers the new-drawing prompt.
pub const new_drawing_value = "__new__"

/// Sentinel `<option>` value that triggers the new-folder prompt.
pub const new_folder_value = "__new_folder__"

pub const blank_source = "fn draw(shape_slider: Int) -> List(Path) {\n  []\n}\n"

/// Premade examples plus a blank drawing — used when localStorage is empty
/// or unreadable.
pub fn default_library() -> Library {
  let premade =
    list.map(examples.all, fn(pair) {
      let #(name, source) = pair
      Drawing(name, source, "", [])
    })
  Library(
    current: blank_name,
    drawings: [Drawing(blank_name, blank_source, "", []), ..premade],
  )
}

/// Load the library from localStorage, or fall back to the defaults.
pub fn load() -> Library {
  case storage_get(storage_key) {
    Error(_) -> default_library()
    Ok(raw) ->
      case decode_library(raw) {
        Ok(lib) -> ensure_usable(lib)
        Error(_) -> default_library()
      }
  }
}

/// Persist the library so the next visit restores drawings, folders, and notes.
pub fn save(lib: Library) -> Nil {
  storage_set(storage_key, encode_library(lib))
}

/// Source text of the named drawing, if it exists.
pub fn source_of(lib: Library, name: String) -> Result(String, Nil) {
  list.find_map(lib.drawings, fn(d) {
    case d.name == name {
      True -> Ok(d.source)
      False -> Error(Nil)
    }
  })
}

/// Source of the currently selected drawing.
pub fn current_source(lib: Library) -> String {
  case source_of(lib, lib.current) {
    Ok(source) -> source
    Error(_) -> blank_source
  }
}

pub fn set_current(lib: Library, name: String) -> Library {
  Library(..lib, current: name)
}

/// Replace the current drawing's source (after an editor edit).
pub fn update_current_source(lib: Library, source: String) -> Library {
  let drawings =
    list.map(lib.drawings, fn(d) {
      case d.name == lib.current {
        True -> Drawing(..d, source:)
        False -> d
      }
    })
  Library(..lib, drawings:)
}

/// Notes on the currently selected drawing.
pub fn current_notes(lib: Library) -> List(NoteBox) {
  case list.find(lib.drawings, fn(d) { d.name == lib.current }) {
    Ok(d) -> d.notes
    Error(_) -> []
  }
}

/// Folder path of the currently selected drawing ("" = library root).
pub fn current_folder(lib: Library) -> String {
  case list.find(lib.drawings, fn(d) { d.name == lib.current }) {
    Ok(d) -> d.folder
    Error(_) -> ""
  }
}

/// Replace the current drawing's notes list.
pub fn update_current_notes(lib: Library, notes: List(NoteBox)) -> Library {
  let drawings =
    list.map(lib.drawings, fn(d) {
      case d.name == lib.current {
        True -> Drawing(..d, notes:)
        False -> d
      }
    })
  Library(..lib, drawings:)
}

/// Update one note on the current drawing by id.
pub fn map_current_note(
  lib: Library,
  note_id: String,
  map: fn(NoteBox) -> NoteBox,
) -> Library {
  let notes =
    list.map(current_notes(lib), fn(n) {
      case n.id == note_id {
        True -> map(n)
        False -> n
      }
    })
  update_current_notes(lib, notes)
}

/// Add (or replace) a drawing and select it.
pub fn add_drawing(
  lib: Library,
  name: String,
  source: String,
  folder: String,
) -> Library {
  let without = list.filter(lib.drawings, fn(d) { d.name != name })
  Library(
    current: name,
    drawings: list.append(without, [Drawing(name, source, folder, [])]),
  )
}

/// Human-readable folder label for optgroups ("judo/drills" → "judo / drills").
pub fn folder_label(folder: String) -> String {
  case folder {
    "" -> "library"
    path -> string.replace(path, "/", " / ")
  }
}

/// Unique folder paths present in the library, sorted, root first.
pub fn folder_paths(lib: Library) -> List(String) {
  lib.drawings
  |> list.map(fn(d) { d.folder })
  |> list.unique
  |> list.sort(string.compare)
}

/// Drawings in a folder, sorted by name.
pub fn drawings_in_folder(lib: Library, folder: String) -> List(Drawing) {
  lib.drawings
  |> list.filter(fn(d) { d.folder == folder })
  |> list.sort(fn(a, b) { string.compare(a.name, b.name) })
}

fn encode_library(lib: Library) -> String {
  json.object([
    #("current", json.string(lib.current)),
    #("drawings", json.array(lib.drawings, encode_drawing)),
  ])
  |> json.to_string
}

fn encode_drawing(d: Drawing) -> json.Json {
  json.object([
    #("name", json.string(d.name)),
    #("source", json.string(d.source)),
    #("folder", json.string(d.folder)),
    #("notes", json.array(d.notes, encode_note)),
  ])
}

fn encode_note(n: NoteBox) -> json.Json {
  json.object([
    #("id", json.string(n.id)),
    #("x", json.float(n.x)),
    #("y", json.float(n.y)),
    #("w", json.float(n.w)),
    #("h", json.float(n.h)),
    #("text", json.string(n.text)),
    #("bold", json.bool(n.bold)),
    #("italic", json.bool(n.italic)),
  ])
}

fn decode_library(raw: String) -> Result(Library, Nil) {
  let note_decoder = {
    use id <- decode.field("id", decode.string)
    use x <- decode.field("x", decode_number())
    use y <- decode.field("y", decode_number())
    use w <- decode.field("w", decode_number())
    use h <- decode.field("h", decode_number())
    use text <- decode.field("text", decode.string)
    use bold <- decode.optional_field("bold", False, decode.bool)
    use italic <- decode.optional_field("italic", False, decode.bool)
    decode.success(NoteBox(id:, x:, y:, w:, h:, text:, bold:, italic:))
  }
  let drawing_decoder = {
    use name <- decode.field("name", decode.string)
    use source <- decode.field("source", decode.string)
    use folder <- decode.optional_field("folder", "", decode.string)
    use notes <- decode.optional_field("notes", [], decode.list(note_decoder))
    decode.success(Drawing(name, source, folder, notes))
  }
  let library_decoder = {
    use current <- decode.field("current", decode.string)
    use drawings <- decode.field("drawings", decode.list(drawing_decoder))
    decode.success(Library(current, drawings))
  }
  json.parse(raw, library_decoder)
  |> result.replace_error(Nil)
}

fn decode_number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, or: [decode.map(decode.int, int.to_float)])
}

/// Make sure a loaded library has defaults, at least one drawing, and a valid current.
fn ensure_usable(lib: Library) -> Library {
  let lib = ensure_defaults_present(lib)
  case lib.drawings {
    [] -> default_library()
    [first, ..] ->
      case source_of(lib, lib.current) {
        Ok(_) -> lib
        Error(_) -> Library(..lib, current: first.name)
      }
  }
}

/// Re-insert any missing premade/blank drawings so examples stay available.
fn ensure_defaults_present(lib: Library) -> Library {
  list.fold(default_library().drawings, lib, fn(acc, d) {
    case source_of(acc, d.name) {
      Ok(_) -> acc
      Error(_) -> Library(..acc, drawings: list.append(acc.drawings, [d]))
    }
  })
}

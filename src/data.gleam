//// The library of saved drawings. A drawing is a name and the source of its draw
//// function.

import examples
import gleam/dynamic/decode
import gleam/json
import gleam/list
import gleam/result

// ── localStorage (data_ffi.mjs) ───────────────────────────────────────────────

/// The string stored in localStorage under key, or an Error if there isn't one.
@external(javascript, "./data_ffi.mjs", "storageGet")
pub fn storage_get(key: String) -> Result(String, Nil)

/// Store value in localStorage under key, replacing anything already there. If that
/// isn't possible, this logs the reason to the browser console.
@external(javascript, "./data_ffi.mjs", "storageSet")
pub fn storage_set(key: String, value: String) -> Nil

// ── The new-drawing prompt (data_ffi.mjs) ─────────────────────────────────────

/// Prompt the user to name a new drawing; "" (empty string) means they
/// cancelled or left it blank.
@external(javascript, "./data_ffi.mjs", "promptDrawingName")
pub fn prompt_drawing_name() -> String

// ── Library ───────────────────────────────────────────────────────────────────

pub type Drawing {
  Drawing(name: String, source: String)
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

pub const blank_source = "fn draw(shape_slider: Int) -> List(Path) {\n  []\n}\n"

/// Premade examples plus a blank drawing — used when localStorage is empty
/// or unreadable.
pub fn default_library() -> Library {
  let premade =
    list.map(examples.all, fn(pair) {
      let #(name, source) = pair
      Drawing(name, source)
    })
  Library(
    current: blank_name,
    drawings: [Drawing(blank_name, blank_source), ..premade],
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

/// Persist the library so the next visit restores drawings and selection.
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
        True -> Drawing(d.name, source)
        False -> d
      }
    })
  Library(..lib, drawings:)
}

/// Add (or replace) a drawing and select it.
pub fn add_drawing(lib: Library, name: String, source: String) -> Library {
  let without = list.filter(lib.drawings, fn(d) { d.name != name })
  Library(
    current: name,
    drawings: list.append(without, [Drawing(name, source)]),
  )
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
  ])
}

fn decode_library(raw: String) -> Result(Library, Nil) {
  let drawing_decoder = {
    use name <- decode.field("name", decode.string)
    use source <- decode.field("source", decode.string)
    decode.success(Drawing(name, source))
  }
  let library_decoder = {
    use current <- decode.field("current", decode.string)
    use drawings <- decode.field("drawings", decode.list(drawing_decoder))
    decode.success(Library(current, drawings))
  }
  json.parse(raw, library_decoder)
  |> result.replace_error(Nil)
}

/// Make sure a loaded library has at least one drawing and a valid current.
fn ensure_usable(lib: Library) -> Library {
  case lib.drawings {
    [] -> default_library()
    [first, ..] ->
      case source_of(lib, lib.current) {
        Ok(_) -> lib
        Error(_) -> Library(..lib, current: first.name)
      }
  }
}

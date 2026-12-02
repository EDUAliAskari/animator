//// Animator -- an application for program-generated drawings.

import builtins
import data.{type Library, type NoteBox, NoteBox}
import drawing
import editor
import errors
import gleam/dynamic/decode
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import lustre
import lustre/attribute as attr
import lustre/effect.{type Effect}
import lustre/element.{type Element}
import lustre/element/html
import lustre/event
import parser
import render
import shape.{type Path}

/// Your app's public address, once you've deployed it in Problem 13, such as
/// "https://your-username.github.io/animator/".
pub const public_url = "https://edualiaskari.github.io/animator/"

/// Set to True if you would like your app's URL included in the course gallery.
pub const include_app_in_gallery = False

/// A link to your video from Problem 14, which anyone with the link can watch.
pub const video_url = "https://drive.google.com/file/d/1y0m2Ou67Sh0G5E5R__l8E3HkbNmeQ4Kg/view?usp=sharing"

/// Set to True if you would like your video included in the course gallery.
pub const include_video_in_gallery = False

/// Shape slider starts at 10 and runs over [0, 100] (see editor reference).
const default_shape = 10

/// Playback rate: 1.0 is normal speed (canvas.mjs default).
const default_speed = 1.0

// ── Model ──────────────────────────────────────────────────────────────────────

pub type DragState {
  DragState(note_id: String, offset_x: Float, offset_y: Float)
}

pub type Model {
  Model(
    // The code in the editor.
    source: String,
    // Whether the code editor is shown.
    code_open: Bool,
    // Human-readable interpretation error, or "" when the drawing is valid.
    error: String,
    // Value passed into draw as shape_slider, in [0, 100].
    shape_slider: Int,
    // Animation rate: 1.0 normal, 0.0 paused, negative plays backward.
    speed: Float,
    // When True, restart the animation when it finishes (loop).
    cycle: Bool,
    // Named drawings (examples + blank + user-added), persisted in localStorage.
    library: Library,
    // Selected note box id on the notes layer, if any.
    selected_note: Option(String),
    // Active drag of a note box, if any.
    drag: Option(DragState),
    // Round note positions to the journal grid while dragging.
    snap_to_grid: Bool,
  )
}

pub type Msg {
  SetCode(String)
  SetShape(Int)
  SetSpeed(Float)
  SetCycle(Bool)
  // Drawing library
  SelectDrawing(String)
  ConfirmNewDrawing(String)
  ConfirmNewFolder(String, String)

  // Journal notes layer
  AddNote
  SelectNote(String)
  UpdateNoteText(String, String)
  ToggleNoteBold
  ToggleNoteItalic
  ToggleSnap
  DeleteSelectedNote
  StartDragNote(String, Float, Float)
  DragPointer(Float, Float)
  EndDrag

  // Layout controls
  ToggleCode
}

// ── Init ───────────────────────────────────────────────────────────────────────

pub fn init(_flags: Nil) -> #(Model, Effect(Msg)) {
  let library = data.load()
  let source = data.current_source(library)
  #(
    Model(
      source:,
      code_open: True,
      error: "",
      shape_slider: default_shape,
      speed: default_speed,
      cycle: False,
      library:,
      selected_note: None,
      drag: None,
      snap_to_grid: False,
    ),
    // Effects that happen automatically at the start go here.
    effect.batch([
      editor.mount(source, SetCode),
      effect.from(fn(dispatch) { dispatch(SetCode(source)) }),
    ]),
  )
}

// Parse and evaluate a draw function at the given shape-slider value, returning
// the rendered paths on success, or a human-readable message on failure.
fn run_source(shape_slider: Int, source: String) -> Result(List(Path), String) {
  case parser.parse_program(source, builtins.global_frame()) {
    Error(msg) -> Error(msg)
    Ok(program) ->
      drawing.try_draw(shape_slider, program)
      // Convert Error(EvalError) to Error(String) with a useful error message.
      |> result.map_error(errors.error_message)
  }
}

/// Push paths to the canvas. When reset is True, restart the reveal from time
/// zero (code edits); shape-slider drags keep the clock so a finished drawing
/// updates in place.
fn push_drawing(
  paths: List(render.RenderPath),
  reset: Bool,
) -> Effect(Msg) {
  effect.from(fn(_dispatch) {
    case reset {
      True -> render.reset_clock()
      False -> Nil
    }
    render.set_drawing(paths)
  })
}

fn set_speed_effect(rate: Float) -> Effect(Msg) {
  effect.from(fn(_dispatch) { render.set_speed(rate) })
}

fn set_cycle_effect(cycle: Bool) -> Effect(Msg) {
  effect.from(fn(_dispatch) { render.set_cycle(cycle) })
}

fn persist_library(lib: Library) -> Effect(Msg) {
  effect.from(fn(_dispatch) { data.save(lib) })
}

/// Re-evaluate the current source at shape_slider and update error + canvas.
fn apply_drawing(
  model: Model,
  shape_slider: Int,
  source: String,
  reset: Bool,
) -> #(Model, Effect(Msg)) {
  case run_source(shape_slider, source) {
    Ok(paths) -> #(
      Model(..model, error: "", shape_slider:, source:),
      push_drawing(render.render_paths(paths, render.default_color), reset),
    )
    Error(msg) -> #(
      Model(..model, error: msg, shape_slider:, source:),
      // Clear the canvas so a stale drawing isn't left beside the error.
      push_drawing([], reset),
    )
  }
}

/// Switch the editor + canvas to `source`, remounting CodeMirror so it shows
/// the new drawing text (mount alone does not fire SetCode).
fn load_drawing_source(
  model: Model,
  library: Library,
  source: String,
) -> #(Model, Effect(Msg)) {
  let model =
    Model(..model, library:, selected_note: None, drag: None)
  let #(model, draw_effect) =
    apply_drawing(model, model.shape_slider, source, True)
  #(
    model,
    effect.batch([
      persist_library(library),
      editor.mount(source, SetCode),
      draw_effect,
    ]),
  )
}

fn with_notes(
  model: Model,
  library: Library,
) -> #(Model, Effect(Msg)) {
  #(Model(..model, library:), persist_library(library))
}

// ── Update ─────────────────────────────────────────────────────────────────────

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ToggleCode -> #(Model(..model, code_open: !model.code_open), effect.none())

    // After each keystroke in the editor, evaluate user code and redraw (or
    // surface a parse/eval error). Restart the animation from the beginning.
    // Also persist the current drawing's source into the library.
    SetCode(text) -> {
      let library = data.update_current_source(model.library, text)
      let model = Model(..model, library:)
      let #(model, draw_effect) =
        apply_drawing(model, model.shape_slider, text, True)
      #(model, effect.batch([persist_library(library), draw_effect]))
    }

    // Shape slider: re-run draw with the new value; keep the clock so a finished
    // drawing updates complete rather than restarting.
    SetShape(n) -> apply_drawing(model, n, model.source, False)

    // Speed slider: only the playback rate changes (positive or negative).
    SetSpeed(rate) -> #(
      Model(..model, speed: rate),
      set_speed_effect(rate),
    )

    SetCycle(cycle) -> #(
      Model(..model, cycle:),
      set_cycle_effect(cycle),
    )

    // Drawing dropdown: switch to another saved drawing, or start the
    // new-drawing / new-folder prompts when a sentinel option is chosen.
    SelectDrawing(value) ->
      case value {
        v if v == data.new_drawing_value -> #(
          model,
          effect.from(fn(dispatch) {
            let name = data.prompt_drawing_name()
            case name {
              "" -> Nil
              n -> dispatch(ConfirmNewDrawing(n))
            }
          }),
        )
        v if v == data.new_folder_value -> #(
          model,
          effect.from(fn(dispatch) {
            let folder = data.prompt_folder_path()
            case folder {
              "" -> Nil
              path -> {
                let name = data.prompt_drawing_name()
                case name {
                  "" -> Nil
                  n -> dispatch(ConfirmNewFolder(path, n))
                }
              }
            }
          }),
        )
        name ->
          case data.source_of(model.library, name) {
            Ok(source) ->
              load_drawing_source(
                model,
                data.set_current(model.library, name),
                source,
              )
            Error(_) -> #(model, effect.none())
          }
      }

    ConfirmNewDrawing(name) -> {
      let folder = data.current_folder(model.library)
      let library =
        data.add_drawing(model.library, name, data.blank_source, folder)
      load_drawing_source(model, library, data.blank_source)
    }

    ConfirmNewFolder(folder, name) -> {
      let library =
        data.add_drawing(model.library, name, data.blank_source, folder)
      load_drawing_source(model, library, data.blank_source)
    }

    AddNote -> {
      let note = data.new_note_at(8.0, 8.0)
      let library =
        data.update_current_notes(model.library, [
          note,
          ..data.current_notes(model.library)
        ])
      let #(model, effect) = with_notes(model, library)
      #(Model(..model, selected_note: Some(note.id)), effect)
    }

    SelectNote(id) -> #(Model(..model, selected_note: Some(id)), effect.none())

    UpdateNoteText(id, text) -> {
      let library =
        data.map_current_note(model.library, id, fn(n) {
          NoteBox(..n, text:)
        })
      with_notes(model, library)
    }

    ToggleNoteBold ->
      case model.selected_note {
        None -> #(model, effect.none())
        Some(id) -> {
          let library =
            data.map_current_note(model.library, id, fn(n) {
              NoteBox(..n, bold: !n.bold)
            })
          with_notes(model, library)
        }
      }

    ToggleNoteItalic ->
      case model.selected_note {
        None -> #(model, effect.none())
        Some(id) -> {
          let library =
            data.map_current_note(model.library, id, fn(n) {
              NoteBox(..n, italic: !n.italic)
            })
          with_notes(model, library)
        }
      }

    ToggleSnap -> #(
      Model(..model, snap_to_grid: !model.snap_to_grid),
      effect.none(),
    )

    DeleteSelectedNote ->
      case model.selected_note {
        None -> #(model, effect.none())
        Some(id) -> {
          let notes =
            list.filter(data.current_notes(model.library), fn(n) {
              n.id != id
            })
          let library = data.update_current_notes(model.library, notes)
          let #(model, effect) = with_notes(model, library)
          #(Model(..model, selected_note: None, drag: None), effect)
        }
      }

    StartDragNote(id, client_x, client_y) -> {
      let #(px, py) = data.pointer_percent(client_x, client_y)
      case
        list.find(data.current_notes(model.library), fn(n) { n.id == id })
      {
        Error(_) -> #(model, effect.none())
        Ok(note) -> #(
          Model(
            ..model,
            selected_note: Some(id),
            drag: Some(DragState(
              note_id: id,
              offset_x: px -. note.x,
              offset_y: py -. note.y,
            )),
          ),
          effect.none(),
        )
      }
    }

    DragPointer(client_x, client_y) ->
      case model.drag {
        None -> #(model, effect.none())
        Some(DragState(note_id:, offset_x:, offset_y:)) -> {
          let #(px, py) = data.pointer_percent(client_x, client_y)
          let raw_x = px -. offset_x
          let raw_y = py -. offset_y
          let #(x, y) = case model.snap_to_grid {
            True -> #(data.snap_coord(raw_x), data.snap_coord(raw_y))
            False -> #(raw_x, raw_y)
          }
          let library =
            data.map_current_note(model.library, note_id, fn(n) {
              NoteBox(..n, x:, y:)
            })
          with_notes(model, library)
        }
      }

    EndDrag ->
      case model.drag {
        None -> #(model, effect.none())
        Some(_) -> #(Model(..model, drag: None), persist_library(model.library))
      }
  }
}

// ── View ──────────────────────────────────────────────────────────────────
//
// Two side-by-side panes: the code editor on the left and its rendered output on
// the right. The code column can be hidden to expand the right pane.

pub fn view(model: Model) -> Element(Msg) {
  let app_class = case model.code_open {
    True -> "app"
    False -> "app code-hidden"
  }
  // Top bar holds "draw code" + drawing/shape/speed so they stay visible even
  // when the code column is collapsed. The code column still exists when hidden
  // (CSS collapses it) so CodeMirror keeps its state across show/hide.
  html.div([attr.class(app_class)], [
    view_top_bar(model),
    html.div([attr.class("workspace")], [
      html.div([attr.class("code-col")], [
        editor.view_panel(),
      ]),
      view_anim(model),
    ]),
  ])
}

fn view_top_bar(model: Model) -> Element(Msg) {
  let toggle = case model.code_open {
    True ->
      html.button(
        [
          attr.class("icon-btn"),
          attr.attribute("title", "Hide code"),
          event.on_click(ToggleCode),
        ],
        [html.text("⟨")],
      )
    False ->
      html.button(
        [
          attr.class("icon-btn"),
          attr.attribute("title", "Show code"),
          event.on_click(ToggleCode),
        ],
        [html.text("⟩")],
      )
  }
  // Left cluster: title + drawing/shape/speed. Notes stay top-right on the canvas.
  html.div([attr.class("top-bar")], [
    html.div([attr.class("top-bar-left")], [
      html.span([attr.class("code-title")], [html.text("draw code")]),
      view_controls(model),
      toggle,
    ]),
  ])
}

fn view_anim(model: Model) -> Element(Msg) {
  let area_attrs = case model.drag {
    None -> [attr.class("canvas-area")]
    Some(_) -> [
      attr.class("canvas-area dragging-note"),
      on_pointer_move(DragPointer),
      on_pointer_up(EndDrag),
    ]
  }
  html.div(area_attrs, [
    view_notes_toolbar(model),
    html.div([attr.class("stage")], [
      html.canvas([attr.id("animation-canvas"), attr.class("canvas")]),
      view_notes_layer(model),
    ]),
    view_error(model),
  ])
}

/// HTML range inputs often emit whole numbers without a decimal ("-2", "2").
/// Gleam's float.parse requires a fractional part, so fall back to int.parse.
fn parse_speed_input(v: String) -> Result(Float, Nil) {
  case float.parse(v) {
    Ok(rate) -> Ok(rate)
    Error(_) ->
      case int.parse(v) {
        Ok(n) -> Ok(int.to_float(n))
        Error(_) -> Error(Nil)
      }
  }
}

fn view_controls(model: Model) -> Element(Msg) {
  html.div([attr.class("controls header-controls")], [
    view_drawing_select(model),
    html.label([attr.class("control")], [
      html.span([attr.class("control-label")], [html.text("shape")]),
      html.input([
        attr.type_("range"),
        attr.min("0"),
        attr.max("100"),
        attr.step("1"),
        attr.value(int.to_string(model.shape_slider)),
        attr.attribute("data-test-id", "shape-slider"),
        event.on_input(fn(v) {
          case int.parse(v) {
            Ok(n) -> SetShape(n)
            Error(_) -> SetShape(model.shape_slider)
          }
        }),
      ]),
    ]),
    html.label([attr.class("control")], [
      html.span([attr.class("control-label")], [html.text("speed")]),
      view_speed_slider(model),
    ]),
    html.label([attr.class("control cycle-control")], [
      html.input([
        attr.type_("checkbox"),
        attr.checked(model.cycle),
        attr.attribute("data-test-id", "cycle-checkbox"),
        event.on_check(SetCycle),
      ]),
      html.span([attr.class("control-label")], [html.text("cycle")]),
    ]),
  ])
}

/// Explicit track + fill layers behind a transparent-track range input so the
/// progress fill left of the thumb is always visible (not browser-dependent).
fn view_speed_slider(model: Model) -> Element(Msg) {
  let wrap_class = case model.speed <. 0.0 {
    True -> "speed-wrap speed-reverse"
    False -> "speed-wrap"
  }
  html.span(
    [
      attr.class(wrap_class),
      attr.styles([#("--speed-pct", speed_fill_pct(model.speed))]),
    ],
    [
      html.span([attr.class("speed-track")], []),
      html.span([attr.class("speed-neg")], []),
      html.span([attr.class("speed-fill")], []),
      html.input([
        attr.type_("range"),
        attr.min("-2"),
        attr.max("2"),
        attr.step("0.1"),
        attr.value(float.to_string(model.speed)),
        attr.class("speed-slider"),
        attr.attribute("data-test-id", "speed-slider"),
        event.on_input(fn(v) {
          case parse_speed_input(v) {
            Ok(rate) -> SetSpeed(rate)
            Error(_) -> SetSpeed(model.speed)
          }
        }),
      ]),
    ],
  )
}

/// Map speed in [-2, 2] to 0%–100% for the custom fill width.
fn speed_fill_pct(speed: Float) -> String {
  let pct = { speed +. 2.0 } /. 4.0 *. 100.0
  let pct = case pct <. 0.0 {
    True -> 0.0
    False ->
      case pct >. 100.0 {
        True -> 100.0
        False -> pct
      }
  }
  float.to_string(pct) <> "%"
}

fn view_drawing_select(model: Model) -> Element(Msg) {
  let groups =
    list.map(data.folder_paths(model.library), fn(folder) {
      let options =
        list.map(data.drawings_in_folder(model.library, folder), fn(d) {
          html.option(
            [
              attr.value(d.name),
              attr.selected(d.name == model.library.current),
            ],
            d.name,
          )
        })
      html.optgroup([attr.attribute("label", data.folder_label(folder))], options)
    })
  let action_options = [
    html.option([attr.value(data.new_drawing_value)], "+ new drawing"),
    html.option([attr.value(data.new_folder_value)], "+ new folder"),
  ]
  html.label([attr.class("control")], [
    html.span([attr.class("control-label")], [html.text("drawing")]),
    html.select(
      [
        attr.class("drawing-select"),
        attr.attribute("data-test-id", "drawing-select"),
        attr.value(model.library.current),
        event.on_change(SelectDrawing),
      ],
      list.append(groups, action_options),
    ),
  ])
}

fn view_notes_toolbar(model: Model) -> Element(Msg) {
  let snap_class = case model.snap_to_grid {
    True -> "icon-btn notes-tool active"
    False -> "icon-btn notes-tool"
  }
  let has_selection = option.is_some(model.selected_note)
  html.div([attr.class("notes-toolbar")], [
    html.span([attr.class("notes-toolbar-label")], [html.text("notes")]),
    html.button(
      [
        attr.class("icon-btn notes-tool"),
        attr.attribute("title", "Add note"),
        event.on_click(AddNote),
      ],
      [html.text("+")],
    ),
    html.button(
      [
        attr.class(case selected_note_flag(model, fn(n) { n.bold }) {
          True -> "icon-btn notes-tool active"
          False -> "icon-btn notes-tool"
        }),
        attr.attribute("title", "Bold"),
        attr.disabled(!has_selection),
        event.on_click(ToggleNoteBold),
      ],
      [html.text("B")],
    ),
    html.button(
      [
        attr.class(case selected_note_flag(model, fn(n) { n.italic }) {
          True -> "icon-btn notes-tool active"
          False -> "icon-btn notes-tool"
        }),
        attr.attribute("title", "Italic"),
        attr.disabled(!has_selection),
        event.on_click(ToggleNoteItalic),
      ],
      [html.text("I")],
    ),
    html.button(
      [
        attr.class(snap_class),
        attr.attribute("title", "Snap to grid"),
        event.on_click(ToggleSnap),
      ],
      [html.text("#")],
    ),
    html.button(
      [
        attr.class("icon-btn notes-tool"),
        attr.attribute("title", "Delete selected note"),
        attr.disabled(!has_selection),
        event.on_click(DeleteSelectedNote),
      ],
      [html.text("×")],
    ),
  ])
}

fn selected_note_flag(model: Model, flag: fn(NoteBox) -> Bool) -> Bool {
  case model.selected_note {
    None -> False
    Some(id) ->
      case list.find(data.current_notes(model.library), fn(n) { n.id == id }) {
        Ok(n) -> flag(n)
        Error(_) -> False
      }
  }
}

fn view_notes_layer(model: Model) -> Element(Msg) {
  let layer_class = case model.snap_to_grid {
    True -> "notes-layer snap-on"
    False -> "notes-layer"
  }
  html.div(
    [attr.class(layer_class)],
    list.map(data.current_notes(model.library), fn(note) {
      view_note_box(model, note)
    }),
  )
}

fn view_note_box(model: Model, note: NoteBox) -> Element(Msg) {
  let selected = case model.selected_note {
    Some(id) if id == note.id -> True
    _ -> False
  }
  let box_class = case selected {
    True -> "note-box selected"
    False -> "note-box"
  }
  let weight = case note.bold {
    True -> "700"
    False -> "400"
  }
  let style = case note.italic {
    True -> "italic"
    False -> "normal"
  }
  html.div(
    [
      attr.class(box_class),
      attr.styles([
        #("left", pct(note.x)),
        #("top", pct(note.y)),
        #("width", pct(note.w)),
        #("height", pct(note.h)),
      ]),
      event.on_click(SelectNote(note.id)),
    ],
    [
      html.div(
        [
          attr.class("note-drag"),
          attr.attribute("title", "Drag note"),
          on_pointer_down(fn(x, y) { StartDragNote(note.id, x, y) }),
        ],
        [html.text("⋮⋮")],
      ),
      html.textarea(
        [
          attr.class("note-text"),
          attr.styles([#("font-weight", weight), #("font-style", style)]),
          attr.attribute("spellcheck", "true"),
          event.on_input(fn(text) { UpdateNoteText(note.id, text) }),
          event.on_focus(SelectNote(note.id)),
        ],
        note.text,
      ),
    ],
  )
}

fn pct(value: Float) -> String {
  float.to_string(value) <> "%"
}

fn decode_client_number() -> decode.Decoder(Float) {
  decode.one_of(decode.float, or: [decode.map(decode.int, int.to_float)])
}

fn on_pointer_down(make: fn(Float, Float) -> Msg) -> attr.Attribute(Msg) {
  event.on("pointerdown", {
    use x <- decode.field("clientX", decode_client_number())
    use y <- decode.field("clientY", decode_client_number())
    decode.success(make(x, y))
  })
  |> event.prevent_default()
  |> event.stop_propagation()
}

fn on_pointer_move(make: fn(Float, Float) -> Msg) -> attr.Attribute(Msg) {
  event.on("pointermove", {
    use x <- decode.field("clientX", decode_client_number())
    use y <- decode.field("clientY", decode_client_number())
    decode.success(make(x, y))
  })
}

fn on_pointer_up(msg: Msg) -> attr.Attribute(Msg) {
  event.on("pointerup", decode.success(msg))
}

fn view_error(model: Model) -> Element(Msg) {
  case model.error {
    "" -> element.none()
    msg -> html.pre([attr.class("output")], [html.text(msg)])
  }
}

// ── Main ───────────────────────────────────────────────────────────────────────

pub fn main() -> Nil {
  let app = lustre.application(init, update, view)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}

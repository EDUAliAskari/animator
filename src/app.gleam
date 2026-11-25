//// Animator -- an application for program-generated drawings.

import builtins
import drawing
import editor
import errors
import gleam/float
import gleam/int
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
pub const public_url = ""

/// Set to True if you would like your app's URL included in the course gallery.
pub const include_app_in_gallery = False

/// A link to your video from Problem 14, which anyone with the link can watch.
pub const video_url = ""

/// Set to True if you would like your video included in the course gallery.
pub const include_video_in_gallery = False

const default_code = "fn draw(shape_slider: Int) -> List(Path) {\n  [Path(Line(Point(0, 0), Point(100, 100)), 0, 10, 2)]\n}\n"

/// Shape slider starts at 10 and runs over [0, 100] (see editor reference).
const default_shape = 10

/// Playback rate: 1.0 is normal speed (canvas.mjs default).
const default_speed = 1.0

// ── Model ──────────────────────────────────────────────────────────────────────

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
  )
}

pub type Msg {
  SetCode(String)
  SetShape(Int)
  SetSpeed(Float)

  // Layout controls
  ToggleCode
}

// ── Init ───────────────────────────────────────────────────────────────────────

pub fn init(_flags: Nil) -> #(Model, Effect(Msg)) {
  #(
    Model(
      source: "",
      code_open: True,
      error: "",
      shape_slider: default_shape,
      speed: default_speed,
    ),
    // Effects that happen automatically at the start go here.
    effect.batch([
      editor.mount(default_code, SetCode),
      effect.from(fn(dispatch) { dispatch(SetCode(default_code)) }),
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

// ── Update ─────────────────────────────────────────────────────────────────────

pub fn update(model: Model, msg: Msg) -> #(Model, Effect(Msg)) {
  case msg {
    ToggleCode -> #(Model(..model, code_open: !model.code_open), effect.none())

    // After each keystroke in the editor, evaluate user code and redraw (or
    // surface a parse/eval error). Restart the animation from the beginning.
    SetCode(text) -> apply_drawing(model, model.shape_slider, text, True)

    // Shape slider: re-run draw with the new value; keep the clock so a finished
    // drawing updates complete rather than restarting.
    SetShape(n) -> apply_drawing(model, n, model.source, False)

    // Speed slider: only the playback rate changes (positive or negative).
    SetSpeed(rate) -> #(
      Model(..model, speed: rate),
      set_speed_effect(rate),
    )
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
  // The code column still exists even when hidden (CSS collapses it) so the
  // mounted CodeMirror editor keeps its state across show/hide.
  html.div([attr.class(app_class)], [
    html.div([attr.class("code-col")], [
      editor.view_panel(ToggleCode),
    ]),
    view_anim(model),
  ])
}

fn view_anim(model: Model) -> Element(Msg) {
  html.div([attr.class("canvas-area")], [
    view_reveal_code(model),
    view_controls(model),
    html.canvas([attr.id("animation-canvas"), attr.class("canvas")]),
    view_error(model),
  ])
}

fn view_controls(model: Model) -> Element(Msg) {
  html.div([attr.class("controls")], [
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
      html.input([
        attr.type_("range"),
        // Negative rates play the drawing backward; 1.0 is normal.
        attr.min("-2"),
        attr.max("2"),
        attr.step("0.1"),
        attr.value(float.to_string(model.speed)),
        attr.attribute("data-test-id", "speed-slider"),
        event.on_input(fn(v) {
          case float.parse(v) {
            Ok(rate) -> SetSpeed(rate)
            Error(_) -> SetSpeed(model.speed)
          }
        }),
      ]),
    ]),
  ])
}

fn view_error(model: Model) -> Element(Msg) {
  case model.error {
    "" -> element.none()
    msg -> html.pre([attr.class("output")], [html.text(msg)])
  }
}

// The button that brings the code column back, overlaid on the top-left of the
// right pane. Nothing is rendered while the column is already showing (its own
// header holds the button that hides it).
fn view_reveal_code(model: Model) -> Element(Msg) {
  case model.code_open {
    True -> element.none()
    False ->
      html.button(
        [
          attr.class("icon-btn reveal-code"),
          attr.attribute("title", "Show code"),
          event.on_click(ToggleCode),
        ],
        [html.text("⟩")],
      )
  }
}

// ── Main ───────────────────────────────────────────────────────────────────────

pub fn main() -> Nil {
  let app = lustre.application(init, update, view)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}

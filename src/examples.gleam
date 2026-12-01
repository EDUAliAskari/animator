//// The drawings that a browser with no saved library starts with: each one's
//// name and source.

pub const all = [
  #(
    "fan",
    "fn draw(shape_slider: Int) -> List(Path) {
  fan(30, Point(-200, -200))
}

fn fan(n: Int, start: Point) -> List(Path) {
  case n > 0 {
    True -> [Path(Line(start, Point(n * 10, 200)), 0, 30, 3), ..fan(n - 1, start)]
    False -> []
  }
}
",
  ),
  #(
    "square_spiral",
    "fn draw(shape_slider: Int) -> List(Path) {
  let turns = 20 + shape_slider / 4
  spiral(Point(0, 0), Point(1, 0), 0, turns)
}

fn spiral(p: Point, d: Point, i: Int, n: Int) -> List(Path) {
  case i == n {
    True -> []
    False -> {
      let len = { i / 2 + 1 } * 24
      let q = Point(p.x + d.x * len, p.y + d.y * len)
      [
        Path(Line(p, q), i * 3, i * 3 + 3, 3),
        ..spiral(q, Point(0 - d.y, d.x), i + 1, n)
      ]
    }
  }
}
",
  ),
  #(
    "string_art",
    "fn draw(shape_slider: Int) -> List(Path) {
  let n = 8 + shape_slider / 10
  list.flatten([
    quadrant(1, 1, n, 0),
    quadrant(-1, 1, n, n + 1),
    quadrant(-1, -1, n, { n + 1 } * 2),
    quadrant(1, -1, n, { n + 1 } * 3),
  ])
}

fn quadrant(sx: Int, sy: Int, n: Int, base: Int) -> List(Path) {
  strings(0, sx, sy, n, base)
}

fn strings(i: Int, sx: Int, sy: Int, n: Int, base: Int) -> List(Path) {
  case i > n {
    True -> []
    False -> {
      let a = Point(sx * 420 * i / n, 0)
      let b = Point(0, sy * 420 * { n - i } / n)
      let t = { base + i } * 2
      [Path(Line(a, b), t, t + 8, 2), ..strings(i + 1, sx, sy, n, base)]
    }
  }
}
",
  ),
  #(
    "tree",
    "fn draw(shape_slider: Int) -> List(Path) {
  let depth = 4 + shape_slider / 20
  branch(Point(0, 420), Point(0, -220), 0, depth)
}

fn branch(p: Point, d: Point, level: Int, depth: Int) -> List(Path) {
  case level == depth {
    True -> []
    False -> {
      let q = Point(p.x + d.x, p.y + d.y)
      let left = Point({ d.x - d.y } / 2, { d.y + d.x } / 2)
      let right = Point({ d.x + d.y } / 2, { d.y - d.x } / 2)
      [
        Path(Line(p, q), level * 4, level * 4 + 4, depth - level),
        ..list.append(
          branch(q, left, level + 1, depth),
          branch(q, right, level + 1, depth),
        )
      ]
    }
  }
}
",
  ),
  #(
    "mandelbrot",
    "fn draw(shape_slider: Int) -> List(Path) {
  let step = 48 - shape_slider / 8
  let step2 = case step < 32 {
    True -> 32
    False -> step
  }
  let max_iter = 4 + shape_slider / 40
  scan(-460, -320, step2, max_iter, 0)
}

fn scan(x: Int, y: Int, step: Int, max_iter: Int, t: Int) -> List(Path) {
  case y > 320 {
    True -> []
    False ->
      case x > 220 {
        True -> scan(-460, y + step, step, max_iter, t + 2)
        False -> {
          let cr = x * 256 / 230
          let ci = y * 256 / 260
          let n = escape(0, 0, cr, ci, 0, max_iter)
          let rest = scan(x + step, y, step, max_iter, t)
          case n < max_iter {
            True -> [
              Path(Line(Point(x, y), Point(x + 5, y)), t + n, t + n + 2, 3),
              ..rest
            ]
            False -> rest
          }
        }
      }
  }
}

fn escape(zr: Int, zi: Int, cr: Int, ci: Int, n: Int, max: Int) -> Int {
  case n >= max {
    True -> max
    False -> {
      let zr2 = zr * zr / 256
      let zi2 = zi * zi / 256
      case zr2 + zi2 > 1024 {
        True -> n
        False -> {
          let nzr = zr2 - zi2 + cr
          let nzi = { 2 * zr * zi } / 256 + ci
          escape(nzr, nzi, cr, ci, n + 1, max)
        }
      }
    }
  }
}
",
  ),
]

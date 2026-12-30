import CGtk
import Foundation
import PlayerCore

/// The reader: the word, and around it only what the moment needs.
final class ReaderPage {
    let widget: Widget
    private let model: AppModel
    private let list: ChapterPanel

    init(model: AppModel) {
        self.model = model
        list = ChapterPanel(model: model)
        let middle = passive(canvas { cr, w, h in Middle.draw(cr, w, h, model) })
        let footer = passive(canvas { cr, w, h in Footer.draw(cr, w, h, model) })
        gtk_widget_set_size_request(footer, -1, 116)
        gtk_widget_set_valign(footer, GTK_ALIGN_END)

        let page = gtk_overlay_new()!
        fill(page)
        gtk_overlay_set_child(page.opaque, model.wordView.widget)
        gtk_overlay_add_overlay(page.opaque, middle)
        gtk_overlay_add_overlay(page.opaque, footer)

        let zoom = model.zoomView
        let dim = canvas { cr, w, h in
            paint(cr, Ink(0, 0.35), CGRect(x: 0, y: 0, width: w, height: h))
            let size = zoom.frame.size
            shadow(cr, CGRect(x: ((w - size.width) / 2).rounded(), y: ((h - size.height) / 2).rounded(), width: size.width, height: size.height), radius: 14, blur: 18, dy: 6, strength: 0.4)
        }

        widget = gtk_overlay_new()
        fill(widget)
        gtk_overlay_set_child(widget.opaque, stack(GTK_ORIENTATION_HORIZONTAL, 0, [page, model.minimapView.widget]))
        for over in [dim, zoom.widget!, list.dim, list.panel] { gtk_overlay_add_overlay(widget.opaque, over) }
        list.follow(widget)

        observe {
            show(model.minimapView.widget, model.minimapVisible)
            gtk_widget_set_opacity(model.minimapView.widget, model.minimapOpacity)
        }
        observe {
            show(dim, model.zoomVisible)
            show(zoom.widget, model.zoomVisible)
        }
        observe {
            _ = (model.cardFraction, model.cardSeconds, model.holding, model.waiting, model.peek, model.settings)
            // Nothing there while words play, so nothing for the screen to put together.
            show(middle, model.token?.tag == .card || !model.playing)
            gtk_widget_queue_draw(middle)
        }
        observe {
            _ = (model.chapterFraction, model.timeLeft, model.wpm, model.slowed, model.speedChanged, model.playing, model.bookPlace)
            _ = (model.stop, model.canGoBack, model.finished, model.settings)
            gtk_widget_queue_draw(footer)
        }
    }
}

/// Along the bottom: the keys while paused, then the time left, the place and the speed over the chapter's progress.
enum Footer {
    static func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double, _ model: AppModel) {
        let (left, right) = (20.0, w - 20)
        let quiet = model.chromeOpacity
        if quiet > 0 {
            cairo_push_group(cr)
            bar(cr, model.chapterFraction, CGRect(x: left, y: h - 12, width: right - left, height: 2), Ink(\.red))
            cairo_pop_group_to_source(cr)
            cairo_paint_with_alpha(cr, quiet)
        }
        let face = Typeface(size: 13, evenDigits: true)
        let middle = h - 32
        func row(_ words: Words, _ x: Double) { words.draw(cr, x, middle - words.size.height / 2) }
        let time = Words(model.finished ? "The end" : model.timeLeft, Ink(\.subtext, quiet), face)
        if quiet > 0 { row(time, left) }
        let speedAlpha = model.speedChanged ? 1 : quiet
        let speed = Words(Wording.speed(model.wpm, slowed: model.slowed), Ink(\.subtext, speedAlpha), face)
        if speedAlpha > 0 { row(speed, right - speed.size.width) }
        guard !model.playing else { return }

        // The first that fits between the two.
        let room = (from: left + time.size.width + 16, to: right - speed.size.width - 16)
        for text in [model.bookPlace.long, model.bookPlace.short] {
            let place = Words(text, Ink(\.faint), face)
            guard place.size.width <= room.to - room.from else { continue }
            row(place, min(max((w - place.size.width) / 2, room.from), room.to - place.size.width))
            break
        }

        var y = middle - 26
        if model.settings.keyHints {
            hints(cr, w, y, model.canGoBack)
            y -= 32
        }
        if let notice = Wording.notice(model.stop) {
            let words = Words(notice, Ink(\.text), Typeface(size: 13))
            let size = words.size
            paint(cr, Ink(\.surface), CGRect(x: (w - size.width) / 2 - 14, y: y - 14, width: size.width + 28, height: 28), radius: 14)
            words.draw(cr, (w - size.width) / 2, y - size.height / 2)
        }
    }

    /// The keys, in one quiet row. Where they don't all fit, the ones needed least go first; it never wraps.
    private static func hints(_ cr: OpaquePointer, _ w: Double, _ y: Double, _ canGoBack: Bool) {
        let face = Typeface(size: 12)
        for rank in [9, 8, 7, 6, 5, 4, 2] {
            let parts = Wording.hints(canGoBack: canGoBack).filter { $0.rank <= rank }
                .map { (Words($0.keys, Ink(\.subtext), face), Words($0.does, Ink(\.faint), face)) }
            let width = parts.reduce(-16) { $0 + $1.0.size.width + 5 + $1.1.size.width + 16 }
            guard width <= w - 40 || rank == 2 else { continue }
            var x = (w - width) / 2
            for (keys, does) in parts {
                keys.draw(cr, x, y - keys.size.height / 2)
                x += keys.size.width + 5
                does.draw(cr, x, y - does.size.height / 2)
                x += does.size.width + 16
            }
            return
        }
    }
}

/// Around the word: a status window, the paused text, or the last page.
enum Middle {
    static func draw(_ cr: OpaquePointer, _ w: Double, _ h: Double, _ model: AppModel) {
        if let token = model.token, token.tag == .card { card(cr, w, h, model, token.text) }
        if model.finished, !model.playing {
            endPage(cr, w, h, model)
        } else if !model.playing, let peek = model.peek, model.token?.tag != .card {
            paragraph(cr, w, h, model, peek)
        }
    }

    /// The text around the word, below its lower guide line and starting where the line does.
    private static func paragraph(_ cr: OpaquePointer, _ w: Double, _ h: Double, _ model: AppModel, _ peek: [AttributedString]) {
        let top = h * 0.42 + model.wordSize(in: CGSize(width: w, height: h)) * 1.05 + 22
        let room = h - (model.settings.keyHints ? 84 : 56) - top
        let width = min(640, w * WordView.column.width)
        guard room > 0 else { return }
        let texts = peek.lazy.map { Words($0, Theme.reading(15).regular, width: width, spacing: 5) }
        let fits = texts.first { $0.size.height <= room } ?? texts.last!
        cairo_save(cr)
        // Not even the paragraph alone may fit; it must not run through the keys.
        cairo_rectangle(cr, 0, top - 4, w, room + 4)
        cairo_clip(cr)
        fits.draw(cr, (w * WordView.column.start).rounded(), top.rounded())
        cairo_restore(cr)
    }

    private static func endPage(_ cr: OpaquePointer, _ w: Double, _ h: Double, _ model: AppModel) {
        guard let book = model.reader?.book else { return }
        // Over the guide lines, which have nothing left to guide.
        paint(cr, Ink(\.base), CGRect(x: 0, y: 0, width: w, height: h - 80))
        let end = Words("The end", Ink(\.text), Typeface(family: Theme.serif, size: 32, weight: 500))
        let title = Words(book.title, Ink(\.subtext), Typeface(size: 13), width: min(420, w - 40), lines: 2, centred: true)
        let height = 150 + 22 + end.size.height + 14 + title.size.height
        var y = ((h - 80 - height) / 2).rounded()
        let cover = CGRect(x: (w / 2).rounded() - 50, y: y, width: 100, height: 150)
        shadow(cr, cover, radius: 6)
        drawCover(cr, model.covers.slot(of: book.id).state, title: book.title, id: book.id, in: cover)
        y += 172
        end.draw(cr, (w - end.size.width) / 2, y)
        title.draw(cr, (w - min(420, w - 40)) / 2, y + end.size.height + 14)
    }

    // MARK: Status windows

    private static func card(_ cr: OpaquePointer, _ w: Double, _ h: Double, _ model: AppModel, _ text: String) {
        let lines = text.split(separator: "\n").map(String.init)
        let (most, room, lift) = (min(w - 80, 620), h - 150, h * 0.16)
        // Under a card that isn't tall there's room left, so it sits where the word does. Big ones step down until they fit.
        var card = Card(lines, size: 18, most: most)
        if card.height + lift <= room {
            card.draw(cr, CGPoint(x: (w - card.width) / 2, y: (h - card.height - lift) / 2), model)
            return
        }
        for size in [18, 15, 12.5, 10.5, 8.5] {
            card = Card(lines, size: size, most: most)
            if card.height <= room { break }
        }
        card.draw(cr, CGPoint(x: (w - card.width) / 2, y: max((h - card.height) / 2, 0)), model)
    }

    private struct Card {
        let size, width, height: Double
        private var placed: [(Words, CGPoint)] = []

        init(_ lines: [String], size: Double, most: Double) {
            self.size = size
            let longest = Double(lines.map(\.count).max() ?? 0)
            width = min(min(max(longest * size * 0.56 + size * 2.8, 360), 620), most).rounded()
            let (pad, gap) = (size * 1.4, size * 0.45)
            let inner = width - 2 * pad
            let head = Words(lines.first ?? "", Ink(\.teal), Typeface(size: size * 1.1, weight: 600), width: inner)
            var y = pad
            placed.append((head, CGPoint(x: pad, y: y)))
            y += head.size.height + gap
            let rest = lines.dropFirst()
            let stats = rest.compactMap(Wording.stat)
            let face = Typeface(size: size, evenDigits: true)
            var strong = face
            strong.weight = 500
            let names = min(stats.map { Words($0.name, Ink(0), face).size.width }.max() ?? 0, inner * 0.5).rounded(.up)
            for line in rest {
                if stats.count >= 2, let stat = Wording.stat(line) {
                    let name = Words(stat.name, Ink(\.subtext), face, width: names)
                    let value = Words(stat.value, Ink(\.text), strong, width: inner - names - size)
                    placed += [(name, CGPoint(x: pad, y: y)), (value, CGPoint(x: pad + names + size, y: y))]
                    y += max(name.size.height, value.size.height) + gap
                } else {
                    let words = Words(line, Ink(\.text), face, width: inner)
                    placed.append((words, CGPoint(x: pad, y: y)))
                    y += words.size.height + gap
                }
            }
            height = (y + size * 0.4 + 16 + pad).rounded()
        }

        func draw(_ cr: OpaquePointer, _ at: CGPoint, _ model: AppModel) {
            let r = CGRect(x: at.x.rounded(), y: at.y.rounded(), width: width, height: height)
            paint(cr, Ink(\.mantle), r, radius: 14)
            outline(cr, Ink(\.teal, 0.5), r, radius: 14)
            for (words, p) in placed { words.draw(cr, r.minX + p.x, r.minY + p.y) }
            let pad = size * 1.4
            let count = Words(Wording.countdown(model), Ink(\.subtext), Typeface(size: 12, evenDigits: true))
            let middle = r.maxY - pad - 8
            count.draw(cr, r.maxX - pad - count.size.width, middle - count.size.height / 2)
            bar(cr, model.cardFraction, CGRect(x: r.minX + pad, y: middle - 1, width: width - 2 * pad - max(count.size.width, 48) - 10, height: 2), Ink(\.teal))
        }
    }
}

extension Typeface {
    var regular: Typeface {
        var t = self
        t.weight = 400
        return t
    }
}

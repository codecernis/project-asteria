//! Just enough XHTML for EPUB chapters: tags in, text blocks out.

use crate::entities::NAMED;

#[derive(Clone, Debug, PartialEq)]
pub enum Kind {
    Heading,
    Para,
    Break,
    Card,
    /// A table or `<pre>` that looks like a status window. Unlike a marked-up card, it may still be an advert.
    Window,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Block {
    pub kind: Kind,
    pub text: String,
}

#[derive(Debug)]
pub enum Event<'a> {
    Open { name: String, attrs: &'a str, closed: bool },
    Close(String),
    /// Still has its entities; see `decode`.
    Text(&'a str),
    /// From a CDATA section: exactly what it says.
    Literal(&'a str),
}

/// Split markup into events. Comments, doctypes and processing instructions are dropped.
pub fn events(src: &str) -> Vec<Event<'_>> {
    let mut out = Vec::new();
    let mut rest = src;
    while let Some(lt) = rest.find('<') {
        if lt > 0 {
            out.push(Event::Text(&rest[..lt]));
        }
        rest = &rest[lt..];
        let skip = |s: &str, end: &str| s.find(end).map_or(s.len(), |i| i + end.len());
        if rest.starts_with("<!--") {
            rest = &rest[skip(rest, "-->")..];
        } else if let Some(body) = rest.strip_prefix("<![CDATA[") {
            let end = body.find("]]>").unwrap_or(body.len());
            out.push(Event::Literal(&body[..end]));
            rest = body.get(end + 3..).unwrap_or("");
        } else if rest.starts_with("<!") || rest.starts_with("<?") {
            rest = &rest[skip(rest, ">")..];
        } else if rest[1..].starts_with(|c: char| c.is_ascii_alphabetic() || c == '/') {
            let end = tag_end(rest);
            let inner = rest[1..end].trim_end_matches('>');
            rest = &rest[end..];
            if let Some(name) = inner.strip_prefix('/') {
                out.push(Event::Close(name.trim().to_ascii_lowercase()));
            } else {
                let closed = inner.ends_with('/');
                let inner = inner.trim_end_matches('/');
                let split = inner.find(char::is_whitespace).unwrap_or(inner.len());
                out.push(Event::Open {
                    name: inner[..split].to_ascii_lowercase(),
                    attrs: &inner[split..],
                    closed,
                });
            }
        } else {
            out.push(Event::Text(&rest[..1]));
            rest = &rest[1..];
        }
    }
    if !rest.is_empty() {
        out.push(Event::Text(rest));
    }
    out
}

/// One past the closing `>`, ignoring any inside quoted attributes. If a quote seems to hold a `>` and then a new tag,
/// or is closed in the middle of a word, it was never closed and the tag ended at that `>`. Another attribute straight
/// after the quote, as in `title="5 > 3"class="x"`, shows that it was closed.
fn tag_end(s: &str) -> usize {
    let mut quote = None;
    let mut quoted_end = None;
    let mut markup = false; // the quote holds tags of its own, as in `title="<b>x</b>"`
    for (i, c) in s.char_indices() {
        let next = |f: fn(char) -> bool| s[i + c.len_utf8()..].starts_with(f);
        match (quote, c) {
            (None, '>') => return i + 1,
            (None, '"' | '\'') => (quote, quoted_end, markup) = (Some(c), None, false),
            (Some(q), _) if q == c => {
                if let (Some(end), false) = (quoted_end, next(|c| c.is_whitespace() || matches!(c, '>' | '/')) || starts_attr(&s[i + 1..])) {
                    return end;
                }
                quote = None;
            }
            (Some(_), '>') if !markup && quoted_end.is_none() => quoted_end = Some(i + 1),
            (Some(_), '<') if next(|c| c.is_ascii_alphabetic() || c == '/') => match quoted_end {
                Some(end) => return end,
                None => markup = true,
            },
            _ => {}
        }
    }
    quote.and(quoted_end).unwrap_or(s.len())
}

/// Whether this begins with `name="` or `name='`.
fn starts_attr(s: &str) -> bool {
    let name = s.trim_start_matches(|c: char| c.is_ascii_alphanumeric() || matches!(c, ':' | '-' | '_' | '.'));
    name.len() < s.len() && name.trim_start().strip_prefix('=').is_some_and(|v| v.trim_start().starts_with(['"', '\'']))
}

pub fn attr(attrs: &str, name: &str) -> Option<String> {
    let mut from = 0;
    while let Some(i) = attrs[from..].find(name) {
        let at = from + i;
        from = at + name.len();
        let clean_start = attrs[..at].chars().next_back().is_none_or(char::is_whitespace);
        let after = attrs[from..].trim_start();
        if let (true, Some(value)) = (clean_start, after.strip_prefix('=')) {
            let value = value.trim_start();
            let quote = value.chars().next()?;
            if quote == '"' || quote == '\'' {
                return value[1..].split(quote).next().map(decode);
            }
        }
    }
    None
}

pub fn decode(s: &str) -> String {
    if !s.contains('&') {
        return s.to_string();
    }
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(amp) = rest.find('&') {
        out.push_str(&rest[..amp]);
        rest = &rest[amp..];
        // No further: looking through all the rest for every `&` takes minutes on a page full of them.
        let semi = rest.bytes().take(11).position(|b| b == b';');
        match semi.and_then(|i| entity(&rest[1..i]).map(|c| (i, c))) {
            Some((i, c)) => {
                out.push(c);
                rest = &rest[i + 1..];
            }
            None => {
                out.push('&');
                rest = &rest[1..];
            }
        }
    }
    out + rest
}

fn entity(name: &str) -> Option<char> {
    if let Some(n) = name.strip_prefix('#') {
        let code = match n.strip_prefix(['x', 'X']) {
            Some(hex) => u32::from_str_radix(hex, 16).ok()?,
            None => n.parse().ok()?,
        };
        return match code {
            0 => Some(char::REPLACEMENT_CHARACTER),
            // Old pages number these as Windows did, and browsers go along with it.
            0x80..=0x9f => WINDOWS_1252.chars().nth(code as usize - 0x80),
            _ => char::from_u32(code),
        };
    }
    NAMED.binary_search_by_key(&name, |e| e.0).ok().and_then(|i| char::from_u32(NAMED[i].1))
}

/// Characters 0x80 to 0x9F. The five Windows never used stand for themselves.
const WINDOWS_1252: &str = "€\u{81}‚ƒ„…†‡ˆ‰Š‹Œ\u{8d}Ž\u{8f}\u{90}‘’“”•–—˜™š›œ\u{9d}žŸ";

const BLOCK_TAGS: &[&str] = &[
    "p", "div", "section", "li", "ul", "ol", "td", "tr", "table", "blockquote", "figure", "header", "body",
    "h1", "h2", "h3", "h4", "h5", "h6", "fieldset", "dt", "dd", "legend", "aside",
];
const SKIP_TAGS: &[&str] = &["head", "nav", "script", "style", "svg", "figcaption"];

fn is_heading(tag: &str) -> bool {
    tag.len() == 2 && tag.starts_with('h') && tag.as_bytes()[1].is_ascii_digit()
}

fn is_note(name: &str, attrs: &str) -> bool {
    let has = |key: &str, words: &[&str]| attr(attrs, key).is_some_and(|v| words.iter().any(|w| v.contains(w)));
    has("epub:type", &["footnote", "endnote", "noteref"])
        || has("class", &["footnote"])
        || (name == "div" || name == "section") && has("id", &["footnotes"])
}

fn is_card(name: &str, attrs: &str) -> bool {
    name == "fieldset" || name == "div" && attr(attrs, "class").is_some_and(|c| c.split_whitespace().any(|w| w == "box"))
}

/// The most words a table or `<pre>` can hold and still be shown whole, as a status window.
const WINDOW_WORDS: usize = 200;

fn decoded(event: &Event) -> Option<String> {
    match event {
        Event::Text(t) => Some(decode(t)),
        Event::Literal(t) => Some(t.to_string()),
        _ => None,
    }
}

/// The lines of the table whose contents start `events`, and how many events it takes up. `None` if it's there for
/// layout: it holds a chapter heading, another table, a lot of words, or a single line.
fn table_window(events: &[Event], keep_notes: bool) -> Option<(Vec<String>, usize)> {
    let mut rows: Vec<Vec<Vec<String>>> = vec![Vec::new()];
    let mut cell: Option<usize> = None;
    let mut words = 0;
    for (i, event) in events.iter().enumerate() {
        let name = match event {
            Event::Open { name, attrs, .. } => {
                if matches!(name.as_str(), "table" | "h1" | "h2" | "pre") || cell.is_none() && !keep_notes && is_note(name, attrs) {
                    return None;
                }
                name
            }
            Event::Close(name) => name,
            Event::Text(t) | Event::Literal(t) => {
                words += t.split_whitespace().count();
                if words > WINDOW_WORDS || cell.is_none() && crate::token::letters(t) > 0 {
                    return None;
                }
                continue;
            }
        };
        let ends = name == "table";
        if !ends && !matches!(name.as_str(), "td" | "th" | "tr") {
            continue;
        }
        if let Some(from) = cell.take() {
            let lines = walk(&events[from..i], keep_notes, true).pop().map(|b| b.text.lines().map(String::from).collect());
            rows.last_mut().expect("starts with one").extend(lines);
        }
        if ends {
            let lines: Vec<String> = rows.into_iter().flat_map(row_lines).collect();
            return (lines.len() >= 2).then_some((lines, i + 1));
        }
        match event {
            Event::Open { closed: false, .. } if name != "tr" => cell = Some(i + 1),
            _ if name == "tr" => rows.push(Vec::new()),
            _ => {}
        }
    }
    None
}

/// `Name` and `Dave` side by side read as `Name: Dave`. Cells of several lines are columns, one after the other.
fn row_lines(cells: Vec<Vec<String>>) -> Vec<String> {
    if cells.iter().any(|c| c.len() > 1) {
        return cells.into_iter().flatten().collect();
    }
    match cells.concat().as_slice() {
        [] => Vec::new(),
        [key, value] => vec![format!("{key}{} {value}", if key.ends_with(':') { "" } else { ":" })],
        more => vec![more.join(" | ")],
    }
}

/// What a `<pre>` says: a status window, story, or nothing if it's a drawing made of characters.
fn preformatted(events: &[Event], keep_notes: bool) -> Vec<Block> {
    let mut text = String::new();
    let mut i = 0;
    while i < events.len() {
        match &events[i] {
            Event::Open { name, attrs, closed: false } if SKIP_TAGS.contains(&name.as_str()) || !keep_notes && is_note(name, attrs) => {
                i += end_of(name, &events[i + 1..]);
            }
            Event::Open { name, .. } if name == "br" || BLOCK_TAGS.contains(&name.as_str()) => text.push('\n'),
            Event::Open { .. } | Event::Close(_) => {}
            event => text.extend(decoded(event)),
        }
        i += 1;
    }
    let (mut real, mut all) = (0, 0);
    for run in text.split(|c: char| !c.is_alphanumeric()) {
        let n = run.chars().count();
        all += n;
        real += if n >= 3 { n } else { 0 };
    }
    if real * 2 < all || all == 0 {
        return Vec::new();
    }
    // Without the frame some are drawn in. Blank lines part the paragraphs.
    let lines: Vec<String> = text
        .lines()
        .map(|l| {
            let l = l.trim_matches(|c: char| c.is_whitespace() || matches!(c, '|' | '\u{2500}'..='\u{257f}'));
            if crate::token::letters(l) > 0 { l.split_whitespace().collect::<Vec<_>>().join(" ") } else { String::new() }
        })
        .collect();
    let filled = lines.iter().filter(|l| !l.is_empty());
    if filled.clone().count() >= 2 && text.split_whitespace().count() <= WINDOW_WORDS {
        return vec![Block { kind: Kind::Window, text: filled.cloned().collect::<Vec<_>>().join("\n") }];
    }
    lines.split(|l| l.is_empty()).filter(|p| !p.is_empty()).map(|p| Block { kind: Kind::Para, text: p.join(" ") }).collect()
}

/// How many events it takes to get past the end of the tag `name`, just opened.
fn end_of(name: &str, events: &[Event]) -> usize {
    let mut depth = 1;
    for (i, event) in events.iter().enumerate() {
        match event {
            Event::Open { name: n, closed: false, .. } if n == name => depth += 1,
            Event::Close(n) if n == name => depth -= 1,
            _ => {}
        }
        if depth == 0 {
            return i + 1;
        }
    }
    events.len()
}

/// Collapse a chapter's markup to blocks. Footnotes and their markers are
/// dropped unless `keep_notes`. A paragraph that is nearly all link is navigation.
pub fn blocks(src: &str, keep_notes: bool) -> Vec<Block> {
    walk(&events(src), keep_notes, false)
}

/// `whole`: everything here is one card.
fn walk(events: &[Event], keep_notes: bool, whole: bool) -> Vec<Block> {
    let mut out: Vec<Block> = Vec::new();
    let mut text = String::new();
    let mut linked = 0; // letters of `text` inside links
    // Open blocks, and how many there were when the open link began: a link nobody closed ends with its block.
    let mut depth = 0usize;
    let mut link: Option<usize> = None;
    let mut heading = false;
    let mut card: Option<(String, usize, Vec<String>)> = whole.then(Default::default);

    fn flush(text: &mut String, linked: &mut usize, heading: bool, lines: Option<&mut Vec<String>>, out: &mut Vec<Block>) {
        let line = text.split_whitespace().collect::<Vec<_>>().join(" ");
        // Contents pages put the number outside the link, so allow a little plain text.
        let all_link = !heading && *linked > 0 && *linked * 10 >= crate::token::letters(&line) * 8;
        text.clear();
        *linked = 0;
        if line.is_empty() || all_link {
            return;
        }
        match lines {
            Some(lines) => lines.push(line),
            None => out.push(Block { kind: if heading { Kind::Heading } else { Kind::Para }, text: line }),
        }
    }

    let mut i = 0;
    while i < events.len() {
        let event = &events[i];
        i += 1;
        match event {
            Event::Text(_) | Event::Literal(_) => {
                let t = decoded(event).unwrap_or_default();
                if link.is_some() {
                    linked += crate::token::letters(&t);
                }
                text.push_str(&t);
            }
            Event::Open { name, attrs, closed } => {
                let closed = *closed;
                if SKIP_TAGS.contains(&name.as_str()) || (!keep_notes && is_note(name, attrs)) {
                    if !closed {
                        i += end_of(name, &events[i..]);
                    }
                    continue;
                }
                if name == "table" && !closed && card.is_none() && link.is_none()
                    && let Some((lines, len)) = table_window(&events[i..], keep_notes)
                {
                    flush(&mut text, &mut linked, heading, None, &mut out);
                    out.push(Block { kind: Kind::Window, text: lines.join("\n") });
                    i += len;
                } else if name == "pre" {
                    if closed {
                        continue;
                    }
                    let len = end_of(name, &events[i..]);
                    flush(&mut text, &mut linked, heading, card.as_mut().map(|c| &mut c.2), &mut out);
                    let found = preformatted(&events[i..i + len], keep_notes);
                    match &mut card {
                        Some((_, _, lines)) => lines.extend(found.iter().flat_map(|b| b.text.lines()).map(String::from)),
                        None => out.extend(found),
                    }
                    i += len;
                } else if name == "br" {
                    match &mut card {
                        Some((_, _, lines)) => flush(&mut text, &mut linked, false, Some(lines), &mut out),
                        None => text.push(' '),
                    }
                } else if name == "a" {
                    // Without an address it's only a place to land, not a link.
                    if !closed {
                        link = attr(attrs, "href").map(|_| depth);
                    }
                } else if name == "hr" || BLOCK_TAGS.contains(&name.as_str()) {
                    flush(&mut text, &mut linked, heading, card.as_mut().map(|c| &mut c.2), &mut out);
                    if name == "hr" && card.is_none() {
                        out.push(Block { kind: Kind::Break, text: String::new() });
                    }
                    if closed {
                        continue;
                    }
                    depth += usize::from(name != "hr");
                    heading = is_heading(name);
                    match &mut card {
                        Some((tag, depth, _)) if tag == name => *depth += 1,
                        None if is_card(name, attrs) => card = Some((name.clone(), 1, Vec::new())),
                        _ => {}
                    }
                }
            }
            Event::Close(name) => {
                if name == "a" {
                    link = None;
                } else if BLOCK_TAGS.contains(&name.as_str()) {
                    flush(&mut text, &mut linked, heading, card.as_mut().map(|c| &mut c.2), &mut out);
                    heading = false;
                    depth = depth.saturating_sub(1);
                    link = link.filter(|&began| began <= depth);
                    if let Some((tag, depth, _)) = &mut card
                        && tag == name
                    {
                        *depth -= 1;
                        if *depth == 0 {
                            let (_, _, lines) = card.take().unwrap();
                            if !lines.is_empty() {
                                out.push(Block { kind: Kind::Card, text: lines.join("\n") });
                            }
                        }
                    }
                }
            }
        }
    }
    let mut lines = card.map(|c| c.2);
    flush(&mut text, &mut linked, heading, lines.as_mut(), &mut out);
    if let Some(lines) = lines.filter(|l| !l.is_empty()) {
        out.push(Block { kind: Kind::Card, text: lines.join("\n") });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn paras(src: &str) -> Vec<String> {
        blocks(src, false).into_iter().map(|b| b.text).collect()
    }

    #[test]
    fn a_heading_that_is_a_link_is_kept() {
        let got: Vec<(Kind, String)> = blocks(r#"<h1><a href="toc.html">Chapter 1</a></h1><p>Hello there friend.</p>"#, false)
            .into_iter()
            .map(|b| (b.kind, b.text))
            .collect();
        assert_eq!(got, [(Kind::Heading, "Chapter 1".to_string()), (Kind::Para, "Hello there friend.".to_string())]);
        assert!(paras(r#"<p><a href="next.html">Next chapter</a></p>"#).is_empty());
    }

    #[test]
    fn footnotes_and_markers_go() {
        assert_eq!(paras(r##"<p>Into Jotun<a href="#fn1" class="footnote-ref" epub:type="noteref">1</a>, Elvish</p>"##), ["Into Jotun, Elvish"]);
        assert_eq!(paras(r##"<p>"A philosopher."<sup><a epub:type="noteref" href="#n1">1</a></sup></p>"##), ["\"A philosopher.\""]);
        assert_eq!(paras(r##"<p>Hi</p><a href="#note1" epub:type="noteref">[NOTE 1]</a><p>there</p>"##), ["Hi", "there"]);
        assert_eq!(paras(r#"<p>Body</p><div id="footnotes"><p>Footnotes:</p><aside epub:type="footnote"><p>1 - Note</p></aside></div>"#), ["Body"]);
        assert_eq!(paras(r#"<p>Body</p><section epub:type='endnotes'><aside><p>Note [1]: x</p></aside></section><p>After</p>"#), ["Body", "After"]);
    }

    #[test]
    fn status_windows_become_one_card() {
        let src = "<p>Look.</p><fieldset><h3>&lt;Main Scenario #1&gt;</h3><p>Category: Main</p><p>Reward: 300 coins</p></fieldset><p>Wow.</p>";
        let b = blocks(src, false);
        assert_eq!(b.len(), 3);
        assert_eq!(b[1], Block { kind: Kind::Card, text: "<Main Scenario #1>\nCategory: Main\nReward: 300 coins".into() });
        let b = blocks(r#"<div class="box"><p><b>Boss battle.</b></p><div><p><b>Threat:</b> Lv.4</p></div></div><p>x</p>"#, false);
        assert_eq!(b[0].text, "Boss battle.\nThreat: Lv.4");
        assert_eq!(b[1].text, "x");
    }

    #[test]
    fn inline_tags_keep_words_together() {
        assert_eq!(paras("<p>He <em>saw</em> it&#8212;fast.</p>"), ["He saw it—fast."]);
        assert_eq!(paras("<p>one<br/>two</p>"), ["one two"]);
        assert_eq!(paras("<p>a &amp; b &lt;c&gt; &bogus; 1 < 2</p>"), ["a & b <c> &bogus; 1 < 2"]);
    }

    #[test]
    fn navigation_links_and_images_go() {
        assert_eq!(paras(r#"<p>Text with <a href="x">a link</a>.</p><ul><li><a href="y">Read Comments</a></li></ul>"#), ["Text with a link."]);
        assert!(paras(r#"<ol><li>1. <a href="1">553 Prologue. Side Story Notice</a></li></ol>"#).is_empty());
        assert!(paras("<nav><ol><li>Chapter 1</li></ol></nav><figure><img src='a'/><figcaption>Cap</figcaption></figure>").is_empty());
    }

    #[test]
    fn broken_markup_does_not_panic() {
        for s in ["<", "<p", "<p>x</div></p></p>", "<fieldset><p>Open", "&", "<a href=\"", "<![CDATA[x", "<!--"] {
            blocks(s, false);
        }
        assert_eq!(blocks("<fieldset><p>Open", false)[0].kind, Kind::Card);
    }

    const STORY: &str = "<p>One more line.</p><p>And the last.</p>";

    #[test]
    fn an_unclosed_link_ends_with_its_paragraph() {
        assert_eq!(paras(&format!(r#"<p>Before.</p><p><a href="x">Link</p>{STORY}"#)), ["Before.", "One more line.", "And the last."]);
        // A link around whole blocks is still one link.
        assert_eq!(paras(&format!(r#"<a href="x"><p>Next</p><p>Chapter</p></a>{STORY}"#)), ["One more line.", "And the last."]);
        // A new link ends the one before it.
        assert_eq!(paras(&format!(r#"<div><a href="x">Back <a href="y">Next</a></div>{STORY}"#)), ["One more line.", "And the last."]);
    }

    #[test]
    fn an_anchor_that_goes_nowhere_is_not_a_link() {
        assert_eq!(paras(r#"<p><a id="p1">Whole paragraph.</a></p><p><a name="p2">Unclosed.</p>"#), ["Whole paragraph.", "Unclosed."]);
        assert_eq!(paras(&format!(r#"<p><a id="p12"/>Text.</p>{STORY}"#)), ["Text.", "One more line.", "And the last."]);
        assert_eq!(paras(&format!(r#"<p><a href="x"/>Text.</p>{STORY}"#)), ["Text.", "One more line.", "And the last."]);
    }

    #[test]
    fn an_unclosed_quote_ends_with_its_tag() {
        assert_eq!(paras(&format!(r#"<p>Before.</p><p class="x>Kept.</p>{STORY}"#)), ["Before.", "Kept.", "One more line.", "And the last."]);
        assert_eq!(paras(r#"<p class="x>Kept.</p><p class="y">Also “kept”.</p>"#), ["Kept.", "Also “kept”."]);
        assert_eq!(paras(r#"<p class='x>Kept, isn't it?"#), ["Kept, isn't it?"]);
        // Marks inside a closed quote are fine.
        assert_eq!(paras(r#"<p title="5 > 3">a</p><p title="<b>x</b>">b</p><p title="a < b">c</p>"#), ["a", "b", "c"]);
    }

    #[test]
    fn attributes_that_touch_are_still_attributes() {
        assert_eq!(paras(r#"<p title="5 > 3"class="x">Kept.</p>"#), ["Kept."]);
        assert_eq!(paras(r#"<p title='5 > 3'epub:type = 'z' id="a">Kept.</p>"#), ["Kept."]);
        // A quote nobody closed, then speech: the words are still the story's.
        assert_eq!(paras(r#"<p class="x>He said "hello there" and left.</p>"#), [r#"He said "hello there" and left."#]);
    }

    #[test]
    fn every_html_entity_is_known() {
        assert_eq!(decode("Caf&eacute; &copy; &times; &frac12; &Omega; &hearts; &euro; &thetasym;"), "Café © × ½ Ω ♥ € ϑ");
        assert_eq!(decode("&nbsp;&amp;&apos;&bogus;&Eacute;"), " &'&bogus;É");
        // NUL isn't a character a page may hold.
        assert_eq!(decode("a&#0;b&#x0;c"), "a\u{fffd}b\u{fffd}c");
    }

    #[test]
    fn old_windows_character_numbers_are_understood() {
        assert_eq!(decode("&#147;It&#146;s late&#133;&#148; &#x97; &#128;5"), "“It’s late…” — €5");
        // Windows never gave this one a meaning.
        assert_eq!(decode("&#129;"), "\u{81}");
    }

    #[test]
    fn many_open_tables_are_quick() {
        let began = std::time::Instant::now();
        blocks(&"<table><tr><td>x".repeat(50_000), false);
        blocks(&"<pre>x".repeat(50_000), false);
        assert!(began.elapsed().as_secs_f64() < 2.0, "{:?}", began.elapsed());
    }

    #[test]
    fn cdata_is_literal() {
        assert_eq!(paras("<p>a &amp; <![CDATA[b &amp; <i>c</i>]]></p>"), ["a & b &amp; <i>c</i>"]);
    }

    #[test]
    fn a_run_of_ampersands_is_quick() {
        let began = std::time::Instant::now();
        assert_eq!(decode(&"&".repeat(100_000)).len(), 100_000);
        assert!(began.elapsed().as_secs_f64() < 2.0, "{:?}", began.elapsed());
    }
}

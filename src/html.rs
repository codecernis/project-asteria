//! Just enough XHTML for EPUB chapters: tags in, text blocks out.

#[derive(Clone, Debug, PartialEq)]
pub enum Kind {
    Heading,
    Para,
    Break,
    Card,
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
    Text(&'a str),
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
            out.push(Event::Text(&body[..end]));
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

/// One past the closing `>`, ignoring any inside quoted attributes.
fn tag_end(s: &str) -> usize {
    let mut quote = None;
    for (i, c) in s.char_indices() {
        match (quote, c) {
            (None, '>') => return i + 1,
            (None, '"' | '\'') => quote = Some(c),
            (Some(q), _) if q == c => quote = None,
            _ => {}
        }
    }
    s.len()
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
        let semi = rest.find(';').filter(|&i| i <= 10);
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
        return char::from_u32(code);
    }
    Some(match name {
        "amp" => '&',
        "lt" => '<',
        "gt" => '>',
        "quot" => '"',
        "apos" => '\'',
        "nbsp" => ' ',
        "mdash" => '—',
        "ndash" => '–',
        "hellip" => '…',
        "lsquo" => '‘',
        "rsquo" => '’',
        "ldquo" => '“',
        "rdquo" => '”',
        _ => return None,
    })
}

const BLOCK_TAGS: &[&str] = &[
    "p", "div", "section", "li", "ul", "ol", "td", "tr", "table", "blockquote", "figure", "header", "body",
    "h1", "h2", "h3", "h4", "h5", "h6", "fieldset", "dt", "dd", "legend", "aside",
];
const SKIP_TAGS: &[&str] = &["head", "nav", "script", "style", "svg", "figcaption", "pre"];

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

/// Collapse a chapter's markup to blocks. Footnotes and their markers are
/// dropped unless `keep_notes`. A paragraph that is nearly all link is navigation.
pub fn blocks(src: &str, keep_notes: bool) -> Vec<Block> {
    let mut out: Vec<Block> = Vec::new();
    let mut text = String::new();
    let mut linked = 0; // letters of `text` inside links
    let mut links = 0usize;
    let mut heading = false;
    let mut skip: Option<(String, usize)> = None;
    let mut card: Option<(String, usize, Vec<String>)> = None;

    fn flush(text: &mut String, linked: &mut usize, heading: bool, lines: Option<&mut Vec<String>>, out: &mut Vec<Block>) {
        let line = text.split_whitespace().collect::<Vec<_>>().join(" ");
        // Contents pages put the number outside the link, so allow a little plain text.
        let all_link = *linked > 0 && *linked * 10 >= crate::token::letters(&line) * 8;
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

    for event in events(src) {
        if let Some((name, depth)) = &mut skip {
            match &event {
                Event::Open { name: n, closed: false, .. } if n == name => *depth += 1,
                Event::Close(n) if n == name => *depth -= 1,
                _ => {}
            }
            if *depth == 0 {
                skip = None;
            }
            continue;
        }
        match event {
            Event::Text(t) => {
                let t = decode(t);
                if links > 0 {
                    linked += crate::token::letters(&t);
                }
                text.push_str(&t);
            }
            Event::Open { name, attrs, closed } => {
                if SKIP_TAGS.contains(&name.as_str()) || (!keep_notes && is_note(&name, attrs)) {
                    if !closed {
                        skip = Some((name, 1));
                    }
                    continue;
                }
                if name == "br" {
                    match &mut card {
                        Some((_, _, lines)) => flush(&mut text, &mut linked, false, Some(lines), &mut out),
                        None => text.push(' '),
                    }
                } else if name == "a" && !closed {
                    links += 1;
                } else if name == "hr" || BLOCK_TAGS.contains(&name.as_str()) {
                    flush(&mut text, &mut linked, heading, card.as_mut().map(|c| &mut c.2), &mut out);
                    if name == "hr" && card.is_none() {
                        out.push(Block { kind: Kind::Break, text: String::new() });
                    }
                    if closed {
                        continue;
                    }
                    heading = is_heading(&name);
                    match &mut card {
                        Some((tag, depth, _)) if *tag == name => *depth += 1,
                        None if is_card(&name, attrs) => card = Some((name, 1, Vec::new())),
                        _ => {}
                    }
                }
            }
            Event::Close(name) => {
                if name == "a" {
                    links = links.saturating_sub(1);
                } else if BLOCK_TAGS.contains(&name.as_str()) {
                    flush(&mut text, &mut linked, heading, card.as_mut().map(|c| &mut c.2), &mut out);
                    heading = false;
                    if let Some((tag, depth, _)) = &mut card
                        && *tag == name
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
}

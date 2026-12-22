//! Blocks to a readable chapter: boilerplate out, special lines tagged.

use crate::html::{Block, Kind};
use crate::token::{self, Tag, Token, letters};
use std::collections::{HashMap, HashSet};

#[derive(Clone, Debug, PartialEq)]
pub struct Para {
    pub tag: Tag,
    pub text: String,
}

#[derive(Clone, Debug)]
pub struct Chapter {
    pub title: String,
    /// The first paragraph is always the title.
    pub paras: Vec<Para>,
    /// Words dropped as a closing author's note.
    pub cut_words: usize,
}

/// How many lines at each end of a chapter are checked for repeats.
const EDGE: usize = 5;

fn words(s: &str) -> usize {
    s.split_whitespace().count()
}

/// Short lines that sit at the top or bottom of at least a quarter of the chapters.
pub fn boilerplate(docs: &[Vec<Block>]) -> HashSet<String> {
    let mut seen: HashMap<&str, usize> = HashMap::new();
    let real: Vec<&Vec<Block>> = docs.iter().filter(|d| d.len() > 10).collect();
    for doc in &real {
        let lines: Vec<&str> =
            doc.iter().filter(|b| matches!(b.kind, Kind::Para | Kind::Heading | Kind::Window)).map(|b| b.text.as_str()).collect();
        let edges: HashSet<&str> = lines.iter().take(EDGE).chain(lines.iter().rev().take(EDGE)).copied().collect();
        for line in edges.into_iter().filter(|l| l.len() < 200 && letters(l) > 0) {
            *seen.entry(line).or_default() += 1;
        }
    }
    let floor = (real.len() / 4).max(4);
    seen.into_iter().filter(|(_, n)| *n >= floor).map(|(l, _)| l.to_string()).collect()
}

/// Translator's notes and site adverts.
fn is_notice(text: &str) -> bool {
    let lower = text.trim_start_matches(['(', '[', '*', ' ']).to_lowercase().replace('’', "'");
    let starts = [
        "t/n", "tl/n", "tn:", "tl:", "tl note", "translator note", "translator's note", "translator:",
        "translated by", "editor's note", "editor:", "note [", "ctrl+",
    ];
    let address = ["http://", "https://", "discord.gg", "patreon.com", "webnovel.com"];
    let phrase = ["read at ", "read latest", "read more at"];
    // Not `T.N.T.`
    let dotted = lower.strip_prefix("t.n").is_some_and(|l| !l.strip_prefix('.').unwrap_or(l).starts_with(char::is_alphabetic));
    dotted || starts.iter().any(|s| lower.starts_with(s))
        || text.len() < 250
            && (address.iter().any(|s| lower.contains(s)) || www_starts_word(&lower) || phrase.iter().any(|s| lower.contains(s)) && has_domain(&lower))
}

/// `www.` counts only where it starts a word: line start, or after whitespace or one of `([<"'/:`.
fn www_starts_word(lower: &str) -> bool {
    lower.match_indices("www.").any(|(i, _)| {
        lower[..i].chars().next_back().is_none_or(|c| c.is_whitespace() || "([<\"'/:".contains(c))
    })
}

/// A word like `novelsite.com` or `www.x`: a dot, then a common ending, then no more letters.
fn has_domain(lower: &str) -> bool {
    lower.split_whitespace().any(|w| {
        www_starts_word(w)
            || [".com", ".net", ".org", ".io", ".co"].iter().any(|tld| {
                w.match_indices(tld).any(|(i, _)| !w[i + tld.len()..].starts_with(char::is_alphabetic))
            })
    })
}

fn is_author_note(text: &str) -> bool {
    let lower = text.to_lowercase().replace('’', "'");
    lower.starts_with("author's note") || lower.starts_with("author note")
}

fn wrapped(text: &str, pairs: &[(char, char)]) -> bool {
    pairs.iter().any(|(a, b)| text.starts_with(*a) && text.ends_with(*b)) && letters(text) > 0
}

fn is_system(text: &str) -> bool {
    wrapped(text, &[('[', ']'), ('<', '>')])
}

/// `Name: Kim Namwoon`, but not `He said: “Go.”`
fn is_field(text: &str) -> bool {
    let Some((key, value)) = text.split_once(':') else { return false };
    let key = key.trim_start_matches(['-', '–', '•', '*', '[', ' ']);
    let value = value.trim_start();
    !value.is_empty()
        && !value.starts_with(['"', '“'])
        && key.starts_with(char::is_uppercase)
        && key.chars().count() <= 28
        && words(key) <= 4
}

/// `¹`-style footnote markers, but not powers like `10²`.
fn strip_superscripts(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    // Whether the word so far has anything but digits in it.
    let mut wordy = false;
    for c in text.chars() {
        if c.is_whitespace() {
            wordy = false;
        } else {
            if matches!(c, '¹' | '²' | '³' | '⁰' | '⁴'..='⁹') && wordy {
                continue;
            }
            wordy |= !c.is_ascii_digit();
        }
        out.push(c);
    }
    out
}

/// A guessed status window without its adverts, and what to treat it as: one line on its own is only a line.
fn window(text: &str, keep_notes: bool) -> (Kind, String) {
    let lines: Vec<&str> = text.lines().filter(|l| keep_notes || !is_notice(l)).collect();
    (if lines.len() > 1 { Kind::Card } else { Kind::Para }, lines.join("\n"))
}

/// Clean one spine document. `None` when there is nothing to read in it.
pub fn chapter(blocks: &[Block], boiler: &HashSet<String>, keep_notes: bool) -> Option<Chapter> {
    let mut title: Vec<String> = Vec::new();
    let mut paras: Vec<Para> = Vec::new();
    let mut body_words = 0;
    let mut cut_words = 0;
    // The same lines `boilerplate()` counted: the first and last few Para and Heading blocks.
    let lines: Vec<usize> =
        blocks.iter().enumerate().filter(|(_, b)| matches!(b.kind, Kind::Para | Kind::Heading | Kind::Window)).map(|(i, _)| i).collect();
    let edge: HashSet<usize> = lines.iter().take(EDGE).chain(lines.iter().rev().take(EDGE)).copied().collect();
    for (i, b) in blocks.iter().enumerate() {
        if !keep_notes && b.kind != Kind::Card && (edge.contains(&i) && boiler.contains(&b.text) || b.kind != Kind::Window && is_notice(&b.text)) {
            continue;
        }
        let text = if keep_notes { b.text.clone() } else { strip_superscripts(&b.text) };
        let (kind, text) = if b.kind == Kind::Window { window(&text, keep_notes) } else { (b.kind.clone(), text) };
        if b.kind == Kind::Window && text.is_empty() {
            continue;
        }
        match kind {
            Kind::Heading if body_words == 0 => title.push(text),
            Kind::Heading => paras.push(Para { tag: Tag::Title, text }),
            Kind::Card => {
                body_words += words(&text);
                paras.push(Para { tag: Tag::Card, text });
            }
            Kind::Para if !keep_notes && is_author_note(&text) => {
                // After a chapter's worth of story, the note runs to the end.
                if body_words >= 300 {
                    cut_words = blocks[i..].iter().map(|b| words(&b.text)).sum();
                    break;
                }
            }
            Kind::Para if letters(&text) > 0 || text.contains(['…', '■', '□', '?', '!']) || text.contains("..") => {
                let tag = if is_system(&text) {
                    Tag::System
                } else if wrapped(&text, &[('「', '」'), ('【', '】'), ('『', '』')]) {
                    Tag::Message
                } else {
                    Tag::Normal
                };
                if letters(&text) > 0 {
                    body_words += words(&text);
                }
                paras.push(Para { tag, text });
            }
            // Rules, and lines of nothing but `***` or `――――`.
            _ => {
                if paras.last().is_some_and(|p| p.tag != Tag::Pause) {
                    paras.push(Para { tag: Tag::Pause, text: String::new() });
                }
            }
        }
    }
    while paras.last().is_some_and(|p| p.tag == Tag::Pause) {
        paras.pop();
    }
    if body_words == 0 {
        return None;
    }
    let title = if title.is_empty() { "Untitled".to_string() } else { title.join(": ") };
    let mut all = vec![Para { tag: Tag::Title, text: title.clone() }];
    all.extend(join_windows(paras).into_iter().flat_map(split_tall));
    Some(Chapter { title, paras: all, cut_words })
}

/// Lines that are a status window the book didn't mark up as one: `[Status]` and two or more `Key: value` lines, or
/// three or more short ones with a number among them, and the plain `Status` above them if there is one.
fn join_windows(paras: Vec<Para>) -> Vec<Para> {
    let mut out = Vec::with_capacity(paras.len());
    let mut i = 0;
    // Up to here the lines are a chat or a list. Looking again from each of them takes minutes on a very long one.
    let mut plain = 0;
    while i < paras.len() {
        let fields = |from: usize| paras[from..].iter().take_while(|p| matches!(p.tag, Tag::System | Tag::Normal) && is_field(&p.text)).count();
        let len = if paras[i].tag == Tag::System && fields(i + 1) >= 2 {
            1 + fields(i + 1)
        } else if i < plain {
            0
        } else {
            let head = usize::from(is_window_title(&paras[i]));
            let run = fields(i + head);
            let lines = &paras[i + head..i + head + run];
            if run >= 3 && lines.iter().all(|p| is_stat(&p.text)) && lines.iter().any(|p| has_number_value(&p.text)) {
                head + run
            } else {
                plain = i + head + run;
                0
            }
        };
        if len > 0 {
            let lines: Vec<&str> = paras[i..i + len].iter().map(|p| p.text.as_str()).collect();
            out.push(Para { tag: Tag::Card, text: lines.join("\n") });
            i += len;
        } else {
            out.push(paras[i].clone());
            i += 1;
        }
    }
    out
}

/// The most lines a card shows at once. At its smallest text the player fits these in its smallest window.
const CARD_LINES: usize = 20;

/// A taller card becomes several of about the same height, or its ends would be off the screen.
fn split_tall(para: Para) -> Vec<Para> {
    let lines: Vec<&str> = para.text.lines().collect();
    if para.tag != Tag::Card || lines.len() <= CARD_LINES {
        return vec![para];
    }
    let height = lines.len().div_ceil(lines.len().div_ceil(CARD_LINES));
    lines.chunks(height).map(|c| Para { tag: Tag::Card, text: c.join("\n") }).collect()
}

/// `Status` or `Dave's Stats`, but not a sentence.
fn is_window_title(p: &Para) -> bool {
    p.tag == Tag::Normal
        && !is_field(&p.text)
        && words(&p.text) <= 4
        && p.text.starts_with(char::is_uppercase)
        && p.text.ends_with(|c: char| c.is_alphanumeric() || c == ':')
}

/// A field with a short value and no number in its name. Chats run longer, and `June 1st, 13:00` is a time.
fn is_stat(field: &str) -> bool {
    field.split_once(':').is_some_and(|(k, v)| words(v) <= 8 && !k.contains(|c: char| c.is_ascii_digit()))
}

/// `Level: 4`, `HP: +20`, but not `Dave: See you at 4`.
fn has_number_value(field: &str) -> bool {
    field.split_once(':').is_some_and(|(_, v)| v.trim_start().trim_start_matches(['+', '-']).starts_with(|c: char| c.is_ascii_digit()))
}

pub fn tokens(chapter: &Chapter) -> Vec<Token> {
    let mut out = Vec::new();
    let mut sentence = 0;
    for (p, para) in chapter.paras.iter().enumerate() {
        match para.tag {
            Tag::Card => out.push(token::card(para.text.clone(), p, &mut sentence)),
            Tag::Pause => out.push(token::pause(token::BREAK_WEIGHT, p, sentence)),
            tag => out.extend(token::tokenize(&para.text, tag, p, &mut sentence)),
        }
    }
    // The closing pause belongs to the last paragraph, so it needs no extra one.
    out.push(token::pause(token::CHAPTER_END_WEIGHT, chapter.paras.len() - 1, sentence));
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::html::blocks;

    fn clean(src: &str) -> Chapter {
        chapter(&blocks(src, false), &HashSet::new(), false).unwrap()
    }

    fn tags(src: &str) -> Vec<Tag> {
        clean(src).paras[1..].iter().map(|p| p.tag).collect()
    }

    #[test]
    fn bracketed_lines_are_tagged() {
        assert_eq!(
            tags("<p>[Skill Acquired]</p><p>「A voice spoke.」</p><p>He used [Character List].</p><p>&lt;Quest&gt;</p>"),
            [Tag::System, Tag::Message, Tag::Normal, Tag::System]
        );
    }

    #[test]
    fn cards_stay_whole() {
        let c = clean("<h1>T</h1><fieldset><p>Name: Kim</p><p>Age: 28</p></fieldset><p>ok</p>");
        let t = tokens(&c);
        let cards: Vec<&Token> = t.iter().filter(|t| t.tag == Tag::Card).collect();
        assert_eq!(cards.len(), 1);
        assert_eq!(cards[0].text, "Name: Kim\nAge: 28");
    }

    #[test]
    fn plain_status_lines_become_a_card() {
        let c = clean("<p>[Status]</p><p>Name: Sim Ah-ryeon</p><p>Title: 'Bird'</p><p>Occupation: Healer, Artist</p><p>[Stamina: E] [Charm: F]</p><p>She sighed.</p>");
        assert_eq!(c.paras[1].tag, Tag::Card);
        assert!(c.paras[1].text.ends_with("[Charm: F]"));
        assert_eq!(c.paras.last().unwrap().text, "She sighed.");
    }

    #[test]
    fn dialogue_after_a_message_is_not_a_card() {
        assert_eq!(tags("<p>[Hello.]</p><p>He said: “Go.”</p><p>She said: “No.”</p>"), [Tag::System, Tag::Normal, Tag::Normal]);
    }

    #[test]
    fn repeated_edge_lines_go_but_sound_effects_stay() {
        let filler: String = (0..12).map(|i| format!("<p>Line {i} of story.</p>")).collect();
        let docs: Vec<Vec<Block>> = (0..20)
            .map(|n| blocks(&format!("<h1>Chapter {n}</h1><h3>Sinnoa</h3>{filler}<p>Bang!</p>{filler}<p>Join us</p>").replace("Line", &format!("Line {n}")), false))
            .collect();
        let boiler = boilerplate(&docs);
        assert!(boiler.contains("Sinnoa") && boiler.contains("Join us"));
        assert!(!boiler.contains("Bang!"));
        let c = chapter(&docs[3], &boiler, false).unwrap();
        assert_eq!(c.title, "Chapter 3");
        assert!(c.paras.iter().any(|p| p.text == "Bang!"));
    }

    #[test]
    fn translator_notes_and_adverts_go() {
        let c = clean("<p>Story.</p><p>T/N: a note</p><p>TL Note: Hi</p><p>Read more at www.site.com</p><p>The translator smiled.</p>");
        assert_eq!(c.paras[1..].iter().map(|p| p.text.as_str()).collect::<Vec<_>>(), ["Story.", "The translator smiled."]);
    }

    #[test]
    fn closing_author_note_is_cut_but_a_short_chapter_is_safe() {
        let story = "<p>word word word word word word word word word word</p>".repeat(40);
        let c = clean(&format!("{story}<p>Author’s Note</p><p>Thanks all!</p>"));
        assert_eq!(c.paras.len(), 41);
        assert_eq!(c.cut_words, 4);
        let c = clean("<p>Short.</p><p>Author's Note: hi</p><p>Still here.</p>");
        assert_eq!(c.paras.last().unwrap().text, "Still here.");
    }

    #[test]
    fn a_long_run_of_superscripts_is_quick() {
        let began = std::time::Instant::now();
        assert_eq!(strip_superscripts(&"a¹".repeat(50_000)).len(), 50_000);
        assert!(began.elapsed().as_secs_f64() < 2.0, "{:?}", began.elapsed());
    }

    #[test]
    fn superscript_markers_go_but_powers_stay() {
        assert_eq!(strip_superscripts("Dokja¹. A hall² is 10² wide"), "Dokja. A hall is 10² wide");
        assert_eq!(strip_superscripts("ID: Princemaker77¹"), "ID: Princemaker77");
    }

    #[test]
    fn scene_breaks_collapse_and_chapter_ends_with_a_long_pause() {
        let c = clean("<hr/><p>One.</p><hr/><p>***</p><p>Two.</p><hr/>");
        assert_eq!(c.paras[1..].iter().map(|p| p.tag).collect::<Vec<_>>(), [Tag::Normal, Tag::Pause, Tag::Normal]);
        let t = tokens(&c);
        assert_eq!((t.last().unwrap().tag, t.last().unwrap().weight), (Tag::Pause, 6.0));
    }

    #[test]
    fn empty_documents_are_skipped() {
        let empty = |src: &str| chapter(&blocks(src, false), &HashSet::new(), false).is_none();
        assert!(empty("<h1>Volume 1</h1><img src='x'/>"));
        assert!(empty("<h1>Volume 4: Undying</h1><p>!</p>"));
    }

    #[test]
    fn ordinary_sentences_are_not_adverts() {
        for t in ["She bought bread at the market.", "She liked to read at night.", "The thread at the hem came loose."] {
            assert!(!is_notice(t), "{t}");
        }
        for t in ["Read at www.example.com for more", "Read latest chapters at novelsite.com", "Support me on patreon.com/x", "https://example.com"] {
            assert!(is_notice(t), "{t}");
        }
    }

    #[test]
    fn awww_is_not_an_address() {
        for t in ["Awww. That was sweet.", "Swwww."] {
            assert!(!is_notice(t), "{t}");
        }
        for t in ["Read at www.example.com", "Visit www.site.net now", "(www.site.com)"] {
            assert!(is_notice(t), "{t}");
        }
    }

    #[test]
    fn boilerplate_in_the_middle_is_story() {
        let filler = |n: usize| -> String { (0..12).map(|i| format!("<p>Line {i} of story {n}.</p>")).collect() };
        let docs: Vec<Vec<Block>> =
            (0..16).map(|n| blocks(&format!("{}<p>Silence.</p><p>No.</p>", filler(n)), false)).collect();
        let boiler = boilerplate(&docs);
        assert!(boiler.contains("No."));
        let texts = |src: &str| -> Vec<String> {
            chapter(&blocks(src, false), &boiler, false).unwrap().paras.into_iter().map(|p| p.text).collect()
        };
        let f = filler(99);
        let (a, b) = f.split_at(f.find("<p>Line 6 ").unwrap());
        assert!(texts(&format!("{a}<p>No.</p>{b}")).iter().any(|t| t == "No."));
        assert!(!texts(&format!("{f}<p>No.</p>")).iter().any(|t| t == "No."));
    }

    fn cards(src: &str) -> Vec<String> {
        clean(src).paras.into_iter().filter(|p| p.tag == Tag::Card).map(|p| p.text).collect()
    }

    fn texts(src: &str) -> Vec<String> {
        clean(src).paras[1..].iter().map(|p| p.text.clone()).collect()
    }

    const STATS: &str = "Name: Dave\nLevel: 4\nStrength: 12";

    #[test]
    fn a_table_of_stats_is_a_card() {
        assert_eq!(cards("<p>Look.</p><table><tr><th>Name</th><td>Dave</td></tr><tr><td>Level:</td><td>4</td></tr><tr><td><p>Strength</p></td><td><b>12</b></td></tr></table><p>Wow.</p>"), [STATS]);
        // One cell holding every line, as Royal Road writes them.
        assert_eq!(cards("<p>Look.</p><table><tbody><tr><td><p>[Level Up!]</p><p>Name: Dave<br/>Level: 4</p></td></tr></tbody></table>"), ["[Level Up!]\nName: Dave\nLevel: 4"]);
        assert_eq!(cards("<p>x</p><table><tr><td>STR</td><td>4</td><td>+1</td></tr><tr><td>DEX</td><td>5</td><td></td></tr></table>"), ["STR | 4 | +1\nDEX: 5"]);
    }

    #[test]
    fn a_table_used_for_layout_is_not_a_card() {
        let c = clean("<table><tr><td></td><td class='chapter'>Chapter 124</td><td></td></tr></table><p>Story.</p>");
        assert!(c.paras.iter().all(|p| p.tag != Tag::Card));
        let c = clean("<table><tr><td><h1>Chapter 1</h1></td></tr><tr><td><p>Story.</p></td></tr></table>");
        assert_eq!((c.title.as_str(), c.paras[1].tag), ("Chapter 1", Tag::Normal));
        // A whole chapter in a table still reads as words, and the stats inside it are still a card.
        let story = "<p>word word word word word word word word word word</p>".repeat(30);
        let c = clean(&format!("<table><tr><td>{story}<table><tr><td>Name</td><td>Dave</td></tr><tr><td>Level</td><td>4</td></tr></table>{story}</td></tr></table>"));
        assert_eq!(c.paras.iter().filter(|p| p.tag == Tag::Card).map(|p| p.text.as_str()).collect::<Vec<_>>(), ["Name: Dave\nLevel: 4"]);
        assert_eq!(c.paras.iter().filter(|p| p.tag == Tag::Normal).count(), 60);
    }

    #[test]
    fn adverts_and_links_in_a_table_still_go() {
        assert_eq!(texts("<p>Story.</p><table><tr><td>Read latest chapters at novelsite.com</td></tr><tr><td>Join discord.gg/x</td></tr></table>"), ["Story."]);
        assert_eq!(texts("<p>Story.</p><table><tr><td><a href='a'>Previous</a></td><td><a href='b'>Next</a></td></tr><tr><td><a href='c'>Contents</a></td></tr></table>"), ["Story."]);
        let docs: Vec<Vec<Block>> = (0..8)
            .map(|n| {
                let filler: String = (0..12).map(|i| format!("<p>Line {i} of story {n}.</p>")).collect();
                blocks(&format!("{filler}<table><tr><td>Thanks for reading</td></tr><tr><td>See you tomorrow</td></tr></table>"), false)
            })
            .collect();
        let c = chapter(&docs[0], &boilerplate(&docs), false).unwrap();
        assert_eq!(c.paras.last().unwrap().text, "Line 11 of story 0.");
    }

    #[test]
    fn preformatted_stats_are_a_card() {
        assert_eq!(cards("<p>Look.</p><pre>Name: Dave\nLevel: 4\nStrength: 12</pre><p>Wow.</p>"), [STATS]);
        assert_eq!(cards("<p>Look.</p><pre>+-----------+\n| Name: Dave |\n| Level: 4 |\n| Strength: 12 |\n+-----------+</pre>"), [STATS]);
    }

    #[test]
    fn preformatted_story_is_read_and_drawings_are_not() {
        assert_eq!(texts("<p>One.</p><pre>He opened\nthe door.</pre><p>Two.</p>")[0], "One.");
        let long = "Many words stood here in\na row on this line.\n\n".repeat(30);
        let t = texts(&format!("<p>One.</p><pre>{long}</pre><p>Two.</p>"));
        assert_eq!((t.len(), t[1].as_str()), (32, "Many words stood here in a row on this line."));
        assert_eq!(texts("<p>One.</p><pre>v v v | v v\n | v \u{96e8} v |\n v | v</pre><p>Two.</p>"), ["One.", "Two."]);
        assert_eq!(texts("<p>One.</p><pre>Read latest chapters at novelsite.com</pre><p>Two.</p>"), ["One.", "Two."]);
    }

    #[test]
    fn stats_under_a_plain_heading_are_a_card() {
        let stats = "<p>Name: Dave</p><p>Level: 4</p><p>Strength: 12</p>";
        assert_eq!(cards(&format!("<p>He looked.</p><p><strong>Status</strong></p>{stats}<p>Wow.</p>")), [format!("Status\n{STATS}")]);
        assert_eq!(cards(&format!("<p>He looked.</p><blockquote>{stats}</blockquote><p>Wow.</p>")), [STATS]);
        assert_eq!(texts(&format!("<p>He looked.</p><blockquote>{stats}</blockquote>"))[0], "He looked.");
    }

    #[test]
    fn a_chat_or_a_list_of_two_is_not_a_card() {
        assert!(cards("<p>x</p><p>Dave: Are you there?</p><p>Kim: Yes.</p><p>Dave: Good.</p>").is_empty());
        // Numbers alone don't make a window: chats, notes and timelines have them too.
        assert!(cards("<p>x</p><p>-Dave: I paid for 300 of them last week. Did anyone pay more?</p><p>-Kim: 10 is about normal</p><p>-Lee: No.</p>").is_empty());
        assert!(cards("<p>Notes</p><p>Present: Dave, Kim, Lee, the goblin king, two of his guards and a cook</p><p>Place: the hall</p><p>Votes: 4</p>").is_empty());
        assert!(cards("<p>x</p><p>June 1st, 13:00. Dave wakes.</p><p>June 2nd, 16:00. Dave sleeps.</p><p>June 3rd, 17:11. Dave wakes.</p>").is_empty());
        assert!(cards("<p>x</p><p>Time: 4 pm</p><p>Place: the square</p><p>He read it twice.</p>").is_empty());
    }

    #[test]
    fn a_window_too_tall_for_the_screen_is_split() {
        let rows = |n: usize| -> String { (1..=n).map(|i| format!("<tr><td>Skill {i}</td><td>{i}</td></tr>")).collect() };
        let heights = |n: usize| -> Vec<usize> { cards(&format!("<p>x</p><table>{}</table>", rows(n))).iter().map(|c| c.lines().count()).collect() };
        assert_eq!(heights(20), [20]);
        assert_eq!(heights(21), [11, 10]);
        assert_eq!(heights(48), [16, 16, 16]);
        let all = cards(&format!("<p>x</p><fieldset><table>{}</table></fieldset>", rows(48))).join("\n");
        assert!(all.starts_with("Skill 1\n1\n") && all.ends_with("Skill 48\n48"));
    }

    #[test]
    fn a_very_long_chat_is_quick() {
        let paras = vec![Para { tag: Tag::Normal, text: "Dave: Hello there".into() }; 50_000];
        let began = std::time::Instant::now();
        assert_eq!(join_windows(paras).len(), 50_000);
        assert!(began.elapsed().as_secs_f64() < 2.0, "{:?}", began.elapsed());
    }

    #[test]
    fn tnt_is_not_a_translators_note() {
        assert!(!is_notice("T.N.T. was stacked to the ceiling."));
        for t in ["T.N: a pun", "T.N. a pun", "(T.N.: a pun)", "T.N - a pun"] {
            assert!(is_notice(t), "{t}");
        }
    }
}

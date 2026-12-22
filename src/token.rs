//! Words to tokens: splitting, anchor letters and duration weights.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Tag {
    Normal,
    System,
    Message,
    Title,
    Pause,
    Card,
}

impl Tag {
    pub fn name(self) -> &'static str {
        match self {
            Tag::Normal => "normal",
            Tag::System => "system",
            Tag::Message => "message",
            Tag::Title => "title",
            Tag::Pause => "pause",
            Tag::Card => "card",
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Token {
    pub text: String,
    pub tag: Tag,
    /// Offset of the anchor letter, in Unicode scalars.
    pub anchor: usize,
    /// Duration as a multiple of one plain word (`60000 / wpm` ms).
    pub weight: f64,
    pub sentence: usize,
    pub paragraph: usize,
    /// True when the next token follows without a space (a split `word—word`).
    pub glue: bool,
}

pub const TITLE_WEIGHT: f64 = 2.5;
pub const BREAK_WEIGHT: f64 = 2.0;
pub const CHAPTER_END_WEIGHT: f64 = 6.0;

/// Which letter to highlight, by letter count.
pub fn anchor_index(letters: usize) -> usize {
    match letters {
        0..=1 => 0,
        2..=5 => 1,
        6..=9 => 2,
        10..=13 => 3,
        _ => 4,
    }
}

pub fn letters(word: &str) -> usize {
    word.chars().filter(|c| c.is_alphanumeric()).count()
}

/// Scalar offset of the anchor letter, skipping quotes and other punctuation.
pub fn anchor_offset(word: &str) -> usize {
    let positions: Vec<usize> =
        word.chars().enumerate().filter(|(_, c)| c.is_alphanumeric()).map(|(i, _)| i).collect();
    if positions.is_empty() {
        return anchor_index(word.chars().count());
    }
    positions[anchor_index(positions.len())]
}

/// L: 1.0 up to 5 letters, then +0.1 a letter, capped at 1.8. The cap is what
/// keeps "Kyaaaaaaaah!" from hanging on screen.
pub fn length_factor(letters: usize) -> f64 {
    (1.0 + 0.1 * letters.saturating_sub(5) as f64).min(1.8)
}

pub fn is_dash(c: char) -> bool {
    matches!(c, '—' | '–' | '―' | 'ㅡ')
}

fn is_opening(c: char) -> bool {
    matches!(c, '「' | '『' | '【' | '《' | '〈' | '（' | '[' | '(' | '<' | '“' | '‘')
}

fn core(word: &str) -> &str {
    word.trim_end_matches(['"', '\'', '”', '’', ')', ']', '】', '」', '』', '>', '》', '*'])
}

fn is_abbreviation(word: &str) -> bool {
    let word = word.trim_start_matches(|c: char| !c.is_alphanumeric());
    matches!(word, "Mr." | "Mrs." | "Ms." | "Dr." | "St." | "Lv." | "vs." | "Ep.")
}

fn is_ellipsis(core: &str) -> bool {
    core.ends_with('…') || core.ends_with("..")
}

fn ends_sentence(word: &str) -> bool {
    let c = core(word);
    !is_ellipsis(c) && !is_abbreviation(c) && c.ends_with(['.', '!', '?', '。', '！', '？'])
}

/// P: the pause after a word, from its closing punctuation.
pub fn pause_factor(word: &str, paragraph_end: bool) -> f64 {
    let c = core(word);
    if paragraph_end {
        2.8
    } else if ends_sentence(word) {
        2.2
    } else if is_ellipsis(c) || c.ends_with([';', ':']) || c.ends_with(is_dash) || c.ends_with("--") {
        1.8
    } else if c.ends_with([',', '，', '、']) {
        1.5
    } else {
        1.0
    }
}

/// Split `word—word` and `word…word` after the mark, and `“a”“b”` between the
/// quotes. Number ranges stay whole.
fn split_glued(word: &str) -> Vec<String> {
    let chars: Vec<char> = word.chars().collect();
    let mut parts = Vec::new();
    let mut start = 0;
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '“' && i > start && chars[i - 1] == '”' {
            parts.push(chars[start..i].iter().collect());
            start = i;
        }
        let mut end = i;
        while end < chars.len() && (is_dash(chars[end]) || chars[end] == '…') {
            end += 1;
        }
        for mark in ['-', '.'] {
            if end == i {
                let run = chars[i..].iter().take_while(|c| **c == mark).count();
                if run >= 2 {
                    end = i + run;
                }
            }
        }
        if end == i {
            i += 1;
            continue;
        }
        let before = chars[start..i].iter().any(|c| c.is_alphanumeric());
        let after = chars[end..].iter().any(|c| c.is_alphanumeric());
        let range = i > 0
            && chars[i - 1].is_ascii_digit()
            && chars.get(end).is_some_and(char::is_ascii_digit);
        // A closing quote or comma right after the mark belongs to this word.
        while after && end < chars.len() && matches!(chars[end], '”' | '’' | ',' | '?' | '!' | ')' | ']') {
            end += 1;
        }
        if before && after && !range {
            parts.push(chars[start..end].iter().collect());
            start = end;
        }
        i = end;
    }
    parts.push(chars[start..].iter().collect());
    parts
}

/// Turn one paragraph into tokens. `sentence` carries on across paragraphs.
pub fn tokenize(text: &str, tag: Tag, paragraph: usize, sentence: &mut usize) -> Vec<Token> {
    let mut words: Vec<(String, bool)> = Vec::new();
    let mut held = String::new();
    for raw in text.split_whitespace() {
        let parts = split_glued(raw);
        let last = parts.len() - 1;
        for (i, part) in parts.into_iter().enumerate() {
            // A dash or stray mark on its own joins the word before it. An opening bracket, or a mark with
            // nothing before it, waits for the word after.
            if !part.chars().any(char::is_alphanumeric)
                && !part.chars().any(|c| c == '…' || c == '.' || c == '■' || c == '□')
            {
                let opens = part.chars().all(is_opening);
                match words.last_mut() {
                    Some(prev) if !opens && held.is_empty() => {
                        // A closing bracket sits tight, or the full stop inside it wouldn't count.
                        if !core(&part).is_empty() {
                            prev.0.push(' ');
                        }
                        prev.0.push_str(&part);
                    }
                    _ => {
                        held.push_str(&part);
                        if !opens {
                            held.push(' ');
                        }
                    }
                }
                continue;
            }
            words.push((std::mem::take(&mut held) + &part, i < last));
        }
    }
    if !held.is_empty() {
        words.push((held.trim_end().to_string(), false));
    }
    let count = words.len();
    let mut tokens = Vec::with_capacity(count);
    for (i, (text, glue)) in words.into_iter().enumerate() {
        let end = i + 1 == count;
        let length = length_factor(letters(&text));
        let pause = if tag == Tag::Title { TITLE_WEIGHT } else { pause_factor(&text, end) };
        let boundary = end || ends_sentence(&text);
        tokens.push(Token {
            anchor: anchor_offset(&text),
            weight: length * pause,
            tag,
            sentence: *sentence,
            paragraph,
            glue,
            text,
        });
        if boundary {
            *sentence += 1;
        }
    }
    tokens
}

/// A status window shown whole. Its time is 6 words plus its length, kept
/// between 10 and 100 words: 2 to 20 seconds at 300 wpm.
pub fn card(text: String, paragraph: usize, sentence: &mut usize) -> Token {
    let words = text.split_whitespace().count() as f64;
    *sentence += 1;
    Token {
        text,
        tag: Tag::Card,
        anchor: 0,
        weight: (6.0 + words).clamp(10.0, 100.0),
        sentence: *sentence - 1,
        paragraph,
        glue: false,
    }
}

pub fn pause(weight: f64, paragraph: usize, sentence: usize) -> Token {
    Token { text: String::new(), tag: Tag::Pause, anchor: 0, weight, sentence, paragraph, glue: false }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn texts(s: &str) -> Vec<String> {
        tokenize(s, Tag::Normal, 0, &mut 0).into_iter().map(|t| t.text).collect()
    }

    #[test]
    fn anchor_index_at_every_boundary() {
        for (n, want) in [(1, 0), (2, 1), (5, 1), (6, 2), (9, 2), (10, 3), (13, 3), (14, 4), (40, 4)] {
            assert_eq!(anchor_index(n), want, "{n} letters");
        }
    }

    #[test]
    fn anchor_skips_punctuation_and_counts_scalars() {
        assert_eq!(anchor_offset("“Hello,”"), 2); // e
        assert_eq!(anchor_offset("I"), 0);
        assert_eq!(anchor_offset("“…”"), 1);
        assert_eq!(anchor_offset("naïveté"), 2); // ï, one scalar
        assert_eq!(anchor_offset("👍yes"), 2); // e
    }

    #[test]
    fn length_factor_grows_then_caps() {
        for (n, want) in [(1, 1.0), (5, 1.0), (6, 1.1), (10, 1.5), (13, 1.8), (30, 1.8)] {
            assert!((length_factor(n) - want).abs() < 1e-9, "{n} letters");
        }
    }

    #[test]
    fn pause_factor_for_each_mark() {
        for (word, want) in [
            ("word", 1.0), ("word,", 1.5), ("word;", 1.8), ("word:", 1.8), ("word—", 1.8),
            ("word…", 1.8), ("word...", 1.8), ("word.", 2.2), ("word!", 2.2), ("word?”", 2.2),
            ("word,”", 1.5), ("Mr.", 1.0), ("…?", 2.2),
        ] {
            assert_eq!(pause_factor(word, false), want, "{word}");
        }
        assert_eq!(pause_factor("word", true), 2.8);
    }

    #[test]
    fn weight_is_length_times_pause() {
        let t = tokenize("Remarkable, yes it is.", Tag::Normal, 0, &mut 0);
        assert!((t[0].weight - 1.5 * 1.5).abs() < 1e-9);
        assert!((t[1].weight - 1.0).abs() < 1e-9);
        assert!((t[3].weight - 2.8).abs() < 1e-9);
        assert!((tokenize("One", Tag::Title, 0, &mut 0)[0].weight - 2.5).abs() < 1e-9);
    }

    #[test]
    fn glued_dashes_split_in_two() {
        assert_eq!(texts("the door—it opened"), ["the", "door—", "it", "opened"]);
        assert_eq!(texts("stop--now"), ["stop--", "now"]);
        assert_eq!(texts("Well…I have"), ["Well…", "I", "have"]);
        assert_eq!(texts("one—two—three"), ["one—", "two—", "three"]);
        assert_eq!(texts("“Magnify,”“Exploit,”"), ["“Magnify,”", "“Exploit,”"]);
        let t = tokenize("door—it", Tag::Normal, 0, &mut 0);
        assert!(t[0].glue && !t[1].glue);
        assert_eq!(t[0].weight, 1.8);
    }

    #[test]
    fn dashes_that_should_not_split() {
        assert_eq!(texts("1990–2000"), ["1990–2000"]);
        assert_eq!(texts("silver-gray"), ["silver-gray"]);
        assert_eq!(texts("“…What?”"), ["“…What?”"]);
        assert_eq!(texts("―Ah, ah."), ["―Ah,", "ah."]);
        assert_eq!(texts("“Wait—”"), ["“Wait—”"]);
        assert_eq!(texts("one — two"), ["one —", "two"]);
    }

    #[test]
    fn an_opening_mark_on_its_own_joins_the_word_after_it() {
        assert_eq!(texts("「 Hello there. 」"), ["「Hello", "there.」"]);
        assert_eq!(texts("– I see."), ["– I", "see."]);
        assert_eq!(texts("- No."), ["- No."]);
        assert_eq!(texts("He said 【 Stop 】 twice"), ["He", "said", "【Stop】", "twice"]);
        assert_eq!(texts("one — two"), ["one —", "two"]);
        // Nothing to join, so it stays as it is.
        assert_eq!(texts("—"), ["—"]);
        assert_eq!(texts("done 「"), ["done", "「"]);
    }

    #[test]
    fn a_spaced_closing_mark_keeps_the_full_stop() {
        let t = tokenize("「 Go. 」 He went.", Tag::Normal, 0, &mut 0);
        assert_eq!(t[0].text, "「Go.」");
        assert_eq!(t[0].weight, 2.2);
        assert_eq!(t[1].sentence, 1);
        assert_eq!(t[0].anchor, 2); // o
    }

    #[test]
    fn long_sound_effects_are_kept_but_capped() {
        let t = tokenize("Kyaaaaaaaaaaaaaaaaaah! he said", Tag::Normal, 0, &mut 0);
        assert_eq!(t[0].text, "Kyaaaaaaaaaaaaaaaaaah!");
        assert!((t[0].weight - 1.8 * 2.2).abs() < 1e-9);
    }

    #[test]
    fn sentences_advance_at_full_stops_only() {
        let t = tokenize("Mr. Fool sat. He waited, then left.", Tag::Normal, 0, &mut 0);
        let ids: Vec<usize> = t.iter().map(|t| t.sentence).collect();
        assert_eq!(ids, [0, 0, 0, 1, 1, 1, 1]);
    }

    #[test]
    fn card_time_is_proportional_and_bounded() {
        let w = |n: usize| card("x ".repeat(n), 0, &mut 0).weight;
        assert_eq!((w(1), w(20), w(500)), (10.0, 26.0, 100.0));
    }
}

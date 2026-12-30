//! The chapter search: which chapters a typed query finds, best first.

use unicode_normalization::{UnicodeNormalization, char::is_combining_mark};
use unicode_segmentation::UnicodeSegmentation;

/// Indices into `titles`. Blank gives all of them. A number gives titles that say it, that row, rows it begins
/// (120 to 129), then titles containing it. Words must all appear in a title, in any order.
pub fn matches<S: AsRef<str>>(query: &str, titles: &[S]) -> Vec<usize> {
    let query = fold(query);
    let words: Vec<&str> = query.split_whitespace().collect();
    if words.is_empty() {
        return (0..titles.len()).collect();
    }
    let mut found = Vec::new();
    let mut taken = vec![false; titles.len()];
    if let [word] = words[..]
        && let Ok(n) = word.parse::<i64>()
        && n > 0
    {
        // A prologue puts "Chapter 12" on row 13, so a title's own number wins. Its first one only:
        // "Chapter 1414: In Modern Day (12)" isn't 12.
        let digits = n.to_string();
        let named = (0..titles.len()).filter(|&i| first_number(titles[i].as_ref()).is_some_and(|d| d == digits));
        let rows = (0..titles.len()).filter(|i| (i + 1).to_string().starts_with(&digits));
        for i in named.chain(rows) {
            if !std::mem::replace(&mut taken[i], true) {
                found.push(i);
            }
        }
    }
    for (i, title) in titles.iter().enumerate() {
        if !taken[i] {
            let title = fold(title.as_ref());
            if words.iter().all(|w| title.contains(w)) {
                found.push(i);
            }
        }
    }
    found
}

fn first_number(title: &str) -> Option<String> {
    let number = |g: &&str| g.chars().next().is_some_and(char::is_numeric);
    let digits: String = title.graphemes(true).skip_while(|g| !number(g)).take_while(number).collect();
    (!digits.is_empty()).then_some(digits)
}

/// Small letters without their accents.
pub(crate) fn fold(text: &str) -> String {
    if text.is_ascii() {
        return text.to_ascii_lowercase();
    }
    text.nfd().filter(|c| !is_combining_mark(*c)).flat_map(char::to_lowercase).nfd().filter(|c| !is_combining_mark(*c)).collect()
}

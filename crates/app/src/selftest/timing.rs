//! Reads for `--seconds` and compares every word change with the formula, as the Swift app's own test does.
//! `--hold` holds Space for that long, then reads on at full speed. `--longest` starts in the longest chapter.

use std::cell::RefCell;
use std::rc::Rc;

use asteria_core::Reader;
use slint::{ComponentHandle, RenderingState};

use super::{has, number, open_book, press, send, until, wait};
use crate::app::App;
use crate::model::Changed;
use crate::platform;

pub async fn run(app: &Rc<App>) -> bool {
    let (seconds, wpm) = (number("--seconds", 120.0), number("--wpm", 300.0));
    if !open_book(app) {
        return false;
    }
    let visible = !has("--no-minimap");
    {
        let mut model = app.model.borrow_mut();
        if model.minimap_visible != visible {
            model.toggle_minimap();
        }
        let Some(reader) = &mut model.reader else { return false };
        if has("--longest") {
            let longest = reader.book().chapters.iter().enumerate().max_by_key(|(_, c)| c.words).map_or(0, |(i, _)| i);
            reader.go_to_chapter(longest);
        }
        let change = wpm as i64 - reader.wpm();
        reader.change_speed(change as _, platform::now());
    }
    app.refresh();
    wait(0.5).await;
    press(app, 49, " ");
    wait(asteria_core::reader::RAMP_SECONDS + 0.5).await;
    if let Some(reader) = &mut app.model.borrow_mut().reader {
        // The formula has no slow start in it, and one now follows every status window.
        reader.ramp_enabled = false;
        // Nobody presses a key for half an hour, which is what nodding off looks like.
        reader.idle_seconds = None;
    }
    if !has("--hold") {
        return measure(app, seconds, wpm, visible).await;
    }
    let slowed = |app: &Rc<App>| app.model.borrow().reader.as_ref().is_some_and(Reader::slowed);
    send(app, true, 49, " ");
    if !until(1.0, || slowed(app)).await {
        return false;
    }
    let slow = measure(app, seconds, wpm / 2.0, visible).await;
    send(app, false, 49, " ");
    until(1.0, || !slowed(app)).await && measure(app, seconds.min(30.0), wpm, visible).await && slow
}

#[derive(Default)]
struct Log {
    shown: Vec<f64>,
    weights: Vec<f64>,
    /// Everything a word change costs, up to handing it to the screen.
    costs: Vec<f64>,
    /// The part of that before Slint starts to draw.
    before: Vec<f64>,
    /// How far into its frame each word's work began.
    waited: Vec<f64>,
    /// When it began and the moment it's due on screen, until it's drawn.
    drawing: Option<(f64, f64)>,
    late: usize,
    /// Handed over, buffers swapped, after it was due.
    late_swap: usize,
    never: usize,
    frames: usize,
    long_frames: usize,
    last: f64,
    /// One frame of this screen, in seconds.
    frame: f64,
}

pub async fn measure(app: &Rc<App>, seconds: f64, wpm: f64, visible: bool) -> bool {
    let log = Rc::new(RefCell::new(Log::default()));
    // Enough for any run here, so the log itself doesn't look like a leak.
    log.borrow_mut().shown.reserve(40_000);
    log.borrow_mut().weights.reserve(40_000);
    log.borrow_mut().costs.reserve(40_000);
    let (to, weak) = (log.clone(), Rc::downgrade(app));
    *app.on_frame.borrow_mut() = Some(Box::new(move |frame, changed| {
        let mut log = to.borrow_mut();
        log.frames += 1;
        if log.last > 0.0 && frame.shown_at - log.last > frame.length * 1.5 {
            log.long_frames += 1;
        }
        log.last = frame.shown_at;
        log.frame = frame.length;
        if changed != Changed::Word {
            return;
        }
        let Some(app) = weak.upgrade() else { return };
        log.shown.push(frame.shown_at);
        log.weights.push(app.model.borrow().reader.as_ref().map_or(0.0, |r| r.token().weight));
        log.waited.push(platform::now() - (frame.shown_at - frame.length));
        if log.drawing.replace((platform::now(), frame.shown_at)).is_some() {
            log.never += 1;
        }
    }));
    let to = log.clone();
    let notifier = app.ui.window().set_rendering_notifier(move |state, _| {
        if matches!(state, RenderingState::BeforeRendering) {
            let mut log = to.borrow_mut();
            if let Some((began, _)) = log.drawing {
                log.before.push(platform::now() - began);
            }
        }
        if !matches!(state, RenderingState::AfterRendering) {
            return;
        }
        let Some((began, due)) = to.borrow_mut().drawing.take() else { return };
        let now = platform::now();
        let mut log = to.borrow_mut();
        log.costs.push(now - began);
        if now > due && has("--explain") {
            println!("    late by {:.1} ms: began {:.1} ms before it was due, {:.1} ms to Slint, {:.1} ms in all", (now - due) * 1000.0,
                (due - began) * 1000.0, log.before.last().unwrap_or(&0.0) * 1000.0, (now - began) * 1000.0);
        }
        log.late += usize::from(now > due);
        let to = to.clone();
        let _ = slint::spawn_local(async move { to.borrow_mut().late_swap += usize::from(platform::now() > due) });
    });
    if let Err(error) = notifier {
        println!("  can't watch it draw: {error}");
    }
    let mut memory: Vec<f64> = Vec::new();
    let end = platform::now() + seconds;
    while platform::now() < end {
        wait((end - platform::now()).clamp(0.001, 60.0)).await;
        memory.push(platform::footprint());
        if seconds >= 120.0 {
            println!("  minute {}: {:.1} MB, {} words", memory.len(), memory[memory.len() - 1], log.borrow().shown.len());
        }
    }
    *app.on_frame.borrow_mut() = None;
    let log = log.take();
    let model = app.model.borrow();
    let Some(reader) = &model.reader else { return false };
    if !reader.playing() || (log.shown.len() as f64) < seconds * wpm / 60.0 / 3.0 {
        println!("  stopped after {} words, playing {}, stop {:?}", log.shown.len(), reader.playing(), reader.stop());
        return false;
    }
    let (mut expected, mut worst) = (0.0f64, 0.0f64);
    for i in 1..log.shown.len() {
        expected += log.weights[i - 1] * 60.0 / wpm;
        worst = worst.max((log.shown[i] - log.shown[0] - expected).abs());
    }
    let measured = log.shown[log.shown.len() - 1] - log.shown[0];
    let drift = (measured - expected).abs() / expected * 100.0;
    println!("{wpm:.0} wpm: {} words in {measured:.3} s, formula says {expected:.3} s, drift {drift:.4}%, worst single word {:.1} ms off",
        log.shown.len(), worst * 1000.0);
    let mut costs = log.costs.clone();
    costs.sort_by(f64::total_cmp);
    if costs.is_empty() {
        println!("  nothing was drawn");
        return false;
    }
    let middle = |times: &[f64]| {
        let mut times = times.to_vec();
        times.sort_by(f64::total_cmp);
        times.get(times.len() / 2).copied().unwrap_or(0.0) * 1000.0
    };
    println!("  typically begun {:.2} ms into the frame, {:.2} ms before Slint draws", middle(&log.waited), middle(&log.before));
    println!("  minimap {}; work per word {:.2} ms typical, {:.2} ms worst; {} late for their frame, {} still swapping when due, {} never drawn; {} of {} frames skipped",
        if visible { "visible" } else { "hidden" }, costs[costs.len() / 2] * 1000.0, costs[costs.len() - 1] * 1000.0, log.late, log.late_swap,
        log.never, log.long_frames, log.frames);
    let mut flat = true;
    if memory.len() >= 10 {
        // The first minutes fill caches; after that a leak would show as a steady climb.
        let early = memory[2..5].iter().copied().fold(0.0, f64::max);
        let last = memory[memory.len() - 3..].iter().copied().fold(f64::MAX, f64::min);
        flat = last - early < 10.0;
        println!("  memory {early:.1} MB early, {last:.1} MB at the end: {}", if flat { "flat" } else { "GROWING" });
    }
    // On a short run, one frame's grain is more than that share.
    (drift < 0.01 || seconds < 120.0 && (measured - expected).abs() < log.frame * 1.02) && log.never == 0 && flat
}

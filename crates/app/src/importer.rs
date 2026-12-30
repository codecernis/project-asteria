//! Runs the bundled compiler on one EPUB at a time and keeps a row for each. It speaks the compiler's `--porcelain`
//! lines; it never touches a pack itself.
//!
//! Nothing here waits: a thread hears what the compiler says and wakes the app, which calls `poll`.

use std::collections::HashSet;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::Arc;
use std::sync::mpsc::{Receiver, Sender, channel};

use crate::platform;

/// Called from any thread when there's something to `poll` for.
pub type Wake = Arc<dyn Fn() + Send + Sync>;

#[derive(Clone, Debug, PartialEq)]
pub enum State {
    Waiting,
    Working(f64),
    Asking,
    Done,
    Failed(String),
}

#[derive(Clone, Debug, PartialEq)]
pub struct Job {
    pub id: u64,
    pub file: PathBuf,
    pub title: Option<String>,
    pub book: Option<String>,
    pub state: State,
    /// Came from the watched folder, so it comes back at the next launch if quit first.
    pub watched: bool,
}

impl Job {
    pub fn needs_you(&self) -> bool {
        matches!(self.state, State::Asking | State::Failed(_))
    }
    /// Not added, failed or turned down yet.
    pub fn unfinished(&self) -> bool {
        matches!(self.state, State::Waiting | State::Working(_) | State::Asking)
    }
    pub fn name(&self) -> String {
        self.title.clone().unwrap_or_else(|| self.file.file_stem().unwrap_or_default().to_string_lossy().into_owned())
    }
}

/// What a `poll` brought.
#[derive(Debug, Default, PartialEq)]
pub struct News {
    /// Books whose packs are now whole on disk.
    pub landed: Vec<String>,
    /// Leftovers were cleared, which can bring back a book whose import died halfway through the swap.
    pub tidied: bool,
}

enum Heard {
    Line(u64, String),
    Ended(u64),
    Tidied,
}

struct Running {
    id: u64,
    child: Child,
    replace: bool,
}

pub struct Importer {
    pub jobs: Vec<Job>,
    /// How long "Added" stays on screen.
    pub done_seconds: f64,
    tool: PathBuf,
    /// The home the app opened, which the compiler must use too.
    home: PathBuf,
    wake: Wake,
    say: Sender<Heard>,
    hear: Receiver<Heard>,
    running: Option<Running>,
    replacing: HashSet<u64>,
    /// The library folder is changing, or the app is going.
    held: bool,
    next: u64,
    /// Rows that say "Added", and when each goes.
    going: Vec<(u64, f64)>,
}

impl Importer {
    /// The compiler sits beside the app's own executable.
    pub fn beside_app() -> PathBuf {
        std::env::current_exe().unwrap_or_default().with_file_name("asteria-book")
    }

    pub fn new(tool: PathBuf, home: &Path, wake: Wake) -> Importer {
        let (say, hear) = channel();
        Importer {
            jobs: Vec::new(), done_seconds: 4.0, tool, home: home.into(), wake, say, hear, running: None, replacing: HashSet::new(), held: false,
            next: 0, going: Vec::new(),
        }
    }

    /// Books added by hand that quitting now would lose.
    pub fn unfinished_by_hand(&self) -> usize {
        self.jobs.iter().filter(|j| j.unfinished() && !j.watched).count()
    }

    pub fn busy(&self) -> bool {
        self.running.is_some()
    }

    pub fn process(&self) -> Option<u32> {
        self.running.as_ref().map(|r| r.child.id())
    }

    /// A file that can't be an EPUB still gets a row saying so.
    pub fn add(&mut self, files: impl IntoIterator<Item = PathBuf>, replace: bool, watched: bool) {
        for file in files {
            let epub = file.extension().is_some_and(|e| e.eq_ignore_ascii_case("epub")) && !file.is_dir();
            let id = self.id();
            if epub && replace {
                self.replacing.insert(id);
            }
            let state = if epub { State::Waiting } else { State::Failed("This isn't an EPUB.".into()) };
            self.jobs.push(Job { id, file, title: None, book: None, state, watched });
        }
        self.pump();
    }

    pub fn replace(&mut self, id: u64) {
        let Some(job) = self.jobs.iter_mut().find(|j| j.id == id && j.state == State::Asking) else { return };
        job.state = State::Waiting;
        self.replacing.insert(id);
        self.pump();
    }

    pub fn replace_all(&mut self) {
        let asking: Vec<u64> = self.jobs.iter().filter(|j| j.state == State::Asking).map(|j| j.id).collect();
        asking.into_iter().for_each(|id| self.replace(id));
    }

    pub fn cancel(&mut self, id: u64) {
        self.jobs.retain(|j| j.id != id);
        if self.is_running(id) {
            self.end();
            self.tidy();
            self.pump();
        }
    }

    pub fn dismiss(&mut self, id: u64) {
        if !self.is_running(id) {
            self.jobs.retain(|j| j.id != id);
        }
    }

    /// A running job hasn't named its book yet, so it might be any of them.
    pub fn unnamed(&self) -> bool {
        self.running.as_ref().is_some_and(|r| self.jobs.iter().any(|j| j.id == r.id && j.book.is_none() && j.state != State::Waiting))
    }

    /// Ends every job for a book, running or queued. `source` also catches a queued job whose book isn't known yet.
    pub fn stop_book(&mut self, id: &str, source: Option<&Path>) {
        let same = |file: &Path| source.is_some_and(|s| file.canonicalize().unwrap_or_else(|_| file.into()) == s.canonicalize().unwrap_or_else(|_| s.into()));
        let theirs: Vec<u64> = self.jobs.iter().filter(|j| j.book.as_deref() == Some(id) || same(&j.file)).map(|j| j.id).collect();
        self.jobs.retain(|j| !theirs.contains(&j.id));
        if self.running.as_ref().is_some_and(|r| theirs.contains(&r.id)) {
            self.end();
            self.tidy_now();
            self.pump();
        }
    }

    /// On quit: nothing may outlive the app. One that finished just as the app quit is done, and isn't asked about again.
    pub fn stop_all(&mut self) {
        self.held = true;
        let Some(running) = &mut self.running else { return };
        let (id, finished) = (running.id, matches!(running.child.try_wait(), Ok(Some(status)) if status.success()));
        self.end();
        if finished && let Some(job) = self.jobs.iter_mut().find(|j| j.id == id) {
            job.state = State::Done;
        }
        self.tidy_now();
    }

    /// Before the library folder changes: whatever isn't finished goes back in the queue, to be built in the new one once
    /// it's let `go`. Each gets a new id, so nothing the old process still has to say is heard.
    pub fn hold(&mut self) {
        self.held = true;
        if let Some(running) = &self.running && running.replace {
            self.replacing.insert(running.id);
        }
        for i in 0..self.jobs.len() {
            if !self.jobs[i].unfinished() {
                continue;
            }
            let (was, id) = (self.jobs[i].id, self.id());
            if self.replacing.remove(&was) {
                self.replacing.insert(id);
            }
            let job = &mut self.jobs[i];
            *job = Job { id, file: std::mem::take(&mut job.file), title: None, book: None, state: State::Waiting, watched: job.watched };
        }
        if self.running.is_some() {
            self.end();
            self.tidy_now();
        }
    }

    pub fn go(&mut self) {
        self.held = false;
        self.pump();
    }

    /// Clears what an import that died left behind. Safe at any time: it leaves a live import's files alone.
    pub fn tidy(&self) {
        let (mut command, say, wake) = (self.command(&["tidy"]), self.say.clone(), self.wake.clone());
        std::thread::spawn(move || {
            let _ = command.stdout(Stdio::null()).status();
            let _ = say.send(Heard::Tidied);
            wake();
        });
    }

    fn tidy_now(&self) {
        let _ = self.command(&["tidy"]).stdout(Stdio::null()).status();
    }

    /// When a row next goes away by itself.
    pub fn due(&self) -> Option<f64> {
        self.going.iter().map(|&(_, at)| at).reduce(f64::min)
    }

    pub fn poll(&mut self, now: f64) -> News {
        let mut news = News::default();
        while let Ok(heard) = self.hear.try_recv() {
            match heard {
                Heard::Line(id, line) => {
                    if let Some(book) = self.heard(id, &line, now) {
                        news.landed.push(book);
                    }
                }
                Heard::Ended(id) if self.is_running(id) => {
                    self.end();
                    // A job that is waiting again was sent back by Replace while this run was ending; that's not a failure.
                    if let Some(job) = self.jobs.iter_mut().find(|j| j.id == id && matches!(j.state, State::Working(_))) {
                        job.state = State::Failed("The import stopped unexpectedly.".into());
                    }
                    self.pump();
                }
                Heard::Ended(_) => {}
                Heard::Tidied => news.tidied = true,
            }
        }
        let gone: Vec<u64> = self.going.iter().filter(|&&(_, at)| now >= at).map(|&(id, _)| id).collect();
        self.going.retain(|(id, _)| !gone.contains(id));
        gone.into_iter().for_each(|id| self.dismiss(id));
        news
    }

    fn heard(&mut self, id: u64, line: &str, now: f64) -> Option<String> {
        let job = self.jobs.iter_mut().find(|j| j.id == id)?;
        let (word, rest) = line.split_once(' ')?;
        let (first, second) = rest.split_once('\t').map_or((rest, None), |(a, b)| (a, Some(b)));
        match word {
            "book" => (job.book, job.title) = (Some(first.into()), second.map(Into::into)),
            "progress" => {
                if let (State::Working(was), Ok(percent)) = (&job.state, rest.parse::<f64>()) {
                    job.state = State::Working(was.max(percent / 100.0));
                }
            }
            "exists" => job.state = State::Asking,
            "failed" => job.state = State::Failed(rest.into()),
            "done" => {
                (job.state, job.book) = (State::Done, Some(first.into()));
                self.going.push((id, now + self.done_seconds));
                return job.book.clone();
            }
            _ => {}
        }
        None
    }

    fn pump(&mut self) {
        while !self.held && self.running.is_none() {
            let Some(i) = self.jobs.iter().position(|j| j.state == State::Waiting) else { return };
            let id = self.jobs[i].id;
            let replace = self.replacing.remove(&id);
            let mut command = self.command(&["import", "--porcelain"]);
            if !replace {
                command.arg("--no-replace");
            }
            command.arg(&self.jobs[i].file).stdout(Stdio::piped());
            let started = command.spawn().ok().and_then(|mut child| Some((child.stdout.take()?, child)));
            let Some((out, child)) = started else {
                self.jobs[i].state = State::Failed("The importer couldn't start.".into());
                continue;
            };
            self.jobs[i].state = State::Working(0.0);
            self.running = Some(Running { id, child, replace });
            let (say, wake) = (self.say.clone(), self.wake.clone());
            std::thread::spawn(move || {
                for line in BufReader::new(out).split(b'\n') {
                    let Ok(line) = line else { break };
                    let _ = say.send(Heard::Line(id, String::from_utf8_lossy(&line).into_owned()));
                    wake();
                }
                let _ = say.send(Heard::Ended(id));
                wake();
            });
        }
    }

    fn command(&self, arguments: &[&str]) -> Command {
        let mut command = Command::new(&self.tool);
        command.args(arguments).env("ASTERIA_HOME", &self.home).stdin(Stdio::null()).stderr(Stdio::null());
        platform::in_background(&mut command);
        command
    }

    fn is_running(&self, id: u64) -> bool {
        self.running.as_ref().is_some_and(|r| r.id == id)
    }

    /// Returns once the process is gone.
    fn end(&mut self) {
        if let Some(mut running) = self.running.take() {
            let _ = running.child.kill();
            let _ = running.child.wait();
        }
    }

    fn id(&mut self) -> u64 {
        self.next += 1;
        self.next
    }
}

impl Drop for Importer {
    fn drop(&mut self) {
        self.stop_all();
    }
}

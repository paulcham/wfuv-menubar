// The Mac demo: the Basic menu, which is written out in index.html, and the four designed looks, drawn here.
// The looks copy mac/Sources/Panels.swift, so change both together.
{
const LOOKS = [["basic", "Basic", "Basic"], ["city", "City Dial", "City"], ["pocket", "Pocket Radio", "Pocket"],
  ["glass", "Hi-Fi Glass", "Hi-Fi"], ["poster", "Song Poster", "Poster"]];
const TRACK = { song: "Wicked Game", artist: "Chris Isaak", album: "Heart Shaped World" };
const RESTING = { song: "Paused", artist: "WFUV 90.7", album: "New York" };
const SEARCH = { song: "Chris Isaak Wicked Game", artist: "Chris Isaak", album: "Chris Isaak Heart Shaped World" };
const KINDS = ["song", "artist", "album"];
const STATION = 90.7, PARKED = 106.4;
const calm = matchMedia("(prefers-reduced-motion: reduce)");

const demo = $("demo"), panel = $("panel"), basic = $("player");
const mac = { look: "city", isPlaying: true, isOpen: true, inSettings: false, service: "Spotify", saved: {} };

// MARK: Drawing helpers

const range = (count, make) => Array.from({ length: count }, (_, i) => make(i)).join("");
const each = (list, make) => list.map(make).join("");
const x = frequency => 17 + (frequency - 88) * 15.3;
const MARKS = Array.from({ length: 41 }, (_, i) => 88 + i / 2);
const box = (left, top, width, height, more = "") => `<rect x="${+left.toFixed(2)}" y="${+top.toFixed(2)}" width="${width}" height="${+height.toFixed(2)}" ${more}/>`;
const dot = (cx, cy, r, more = "") => `<circle cx="${cx}" cy="${+cy.toFixed(2)}" r="${+r.toFixed(2)}" ${more}/>`;
const words = (text, left, middle, size, weight, more = "") => `<text x="${left}" y="${middle}" dy=".35em" font-size="${size}" font-weight="${weight}" ${more}>${text}</text>`;
const centered = 'text-anchor="middle"';
const drawing = (width, height, inside, more = "") => `<svg width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" aria-hidden="true" ${more}>${inside}</svg>`;
const icon = (inside, name = "") => `<svg viewBox="0 0 18 18" aria-hidden="true" class="${name}">${inside}</svg>`;

const ICONS = {
  plus: '<circle cx="9" cy="9" r="7.6"/><path d="M9 5.5V12.5M5.5 9H12.5"/>',
  saved: '<path fill="currentColor" stroke="none" fill-rule="evenodd" d="M9 .7a8.3 8.3 0 1 0 0 16.6A8.3 8.3 0 0 0 9 .7ZM13.1 7.3 8.6 12.3a.85.85 0 0 1-1.2 0L5 9.9 6.2 8.700 8 10.500 11.900 6.100Z"/>',
  link: '<path d="M7.35 10.65C8 11.3 8.88 11.66 9.79 11.66 10.7 11.66 11.58 11.3 12.23 10.65L15.18 7.7C16.52 6.36 16.52 4.16 15.18 2.82 13.84 1.48 11.64 1.48 10.3 2.82L8.85 4.27M10.65 7.35C10 6.7 9.12 6.34 8.21 6.34 7.3 6.34 6.42 6.7 5.77 7.35L2.82 10.3C1.48 11.64 1.48 13.84 2.82 15.18 4.16 16.52 6.36 16.52 7.7 15.18L9.15 13.73"/>',
  copied: '<path d="M3.6 9.5 7.2 13.1 14.4 5.1"/>',
  open: '<rect x="1.9" y="1.9" width="14.2" height="14.2" rx="4"/><path d="M6.3 11.7 11.7 6.3M7.4 6.3H11.7V10.6"/>',
  settings: '<path d="M2 5.2H9.3M13.7 5.2H16M2 12.8H4.3M8.7 12.8H16"/><circle cx="11.5" cy="5.2" r="2.2"/><circle cx="6.5" cy="12.8" r="2.2"/>',
};

// The app's own dice, so the skyline comes out the same.
const dice = seed => () => (seed = seed * 16807 % 2147483647) / 2147483647;

// MARK: Pieces every look shares

const links = kind => `<button type="button" class="icon" data-copy="${kind}" aria-label="Copy ${kind} link">${icon(ICONS.link, "off")}${icon(ICONS.copied, "on")}</button>`
  + `<a class="icon" data-open="${kind}">${icon(ICONS.open)}</a>`;
const save = kind => kind === "artist"
  ? '<button type="button" class="pill" data-save="artist"><span></span></button>'
  : `<button type="button" class="icon" data-save="${kind}" aria-label="Save ${kind}">${icon(ICONS.plus, "off")}${icon(ICONS.saved, "on")}</button>`;
const lines = () => `<div class="lines">${each(KINDS, kind => `<div class="line ${kind}"><a class="text" data-text="${kind}"></a><span class="tools">${save(kind)}${links(kind)}</span></div>`)}</div>`;
const support = '<a href="https://wfuv.org/membership">Support WFUV</a>';
const gear = `<button type="button" class="icon" data-do="settings" aria-label="Settings">${icon(ICONS.settings)}</button>`;
const foot = `<div class="foot">${support}${gear}</div>`;
const press = `<button type="button" class="press" data-do="play"><svg class="halt" viewBox="0 0 22 22" aria-hidden="true"><rect x="4.5" y="3.5" width="4.6" height="15" rx="1.2"/><rect x="12.9" y="3.5" width="4.6" height="15" rx="1.2"/></svg><svg class="go" viewBox="0 0 22 22" aria-hidden="true"><path d="M6.6 3 19 11 6.6 19Z"/></svg></button>`;

let gradients = 0;
const picture = look => {
  const id = `look${gradients++}`;
  const fade = (from, to, bottom) => `<linearGradient id="${id}" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="${bottom}"><stop stop-color="${from}"/><stop offset="1" stop-color="${to}"/></linearGradient>`;
  return drawing(52, 38, {
    basic: () => box(0, 0, 52, 38, 'fill="#ececee"') + each([[8, 30], [15, 22], [22, 26], [29, 18]], ([y, width]) => box(8, y, width, 2.5, 'fill="#5a5a60"')),
    city: () => fade("#d64563", "#f7c56b", 32) + box(0, 0, 52, 38, `fill="url(#${id})"`) + dot(39, 12, 6, 'fill="#ffe9b8"')
      + `<g fill="#24121d">${each([[0, 12], [6, 16], [18, 11], [24, 22], [31, 14], [38, 10], [45, 15]], ([left, height]) => box(left, 32 - height, 7, height))}${box(0, 29, 52, 9)}</g>` + box(8, 30, 10, 4, 'fill="#e2263f"'),
    pocket: () => box(0, 0, 52, 38, 'fill="#62aee2"') + `<g fill="#123c5c">${range(20, i => dot(7 + i % 4 * 5, 9 + Math.floor(i / 4) * 5, 1.4))}</g>`
      + dot(37, 19, 11, 'fill="#fbf5e6"') + dot(37, 19, 5, 'fill="#cf1f37"'),
    glass: () => fade("#d06a18", "#ffc562", 21) + box(0, 0, 52, 38, 'fill="#110d0a"') + box(0, 0, 52, 21, `fill="url(#${id})"`)
      + `<g fill="#231003">${range(9, i => box(6 + i * 5, 8, 1, i % 2 ? 4 : 7))}</g>` + box(14, 0, 1.6, 21, 'fill="#d3122c"') + dot(42, 30, 4.5, 'fill="#e4ddd1"') + box(6, 26, 18, 8, 'fill="#ffd894"'),
    poster: () => box(0, 0, 52, 38, 'fill="#cf1f37"') + `<g fill="#fff3df">${words("90.7", 26, 15, 27, 400, centered + ' font-family="League Gothic"')}${box(0, 29, 52, 1.5)}${range(11, i => box(2 + i * 4.8, 30, 1, i % 2 ? 3.5 : 6))}</g>`,
  }[look]());
};
const pictures = () => `<div class="looks" role="group" aria-label="Look">${each(LOOKS, ([look, name, short]) => `<button type="button" data-look="${look}" title="${name}">${picture(look)}<span>${short}</span></button>`)}</div>`;

// MARK: The looks

const city = () => {
  const ground = 166, tower = x(STATION), roll = dice(90707);
  let far = "", near = "", windows = "", left = -4;
  while (left < 340) {
    const width = 12 + roll() * 16, height = 26 + roll() * 38;
    far += box(left, ground - height, width.toFixed(2), height);
    left += width + roll() * 3;
  }
  const light = (from, top, width, height, band) => {
    for (let y = top + 5; y < top + height - 7; y += 6)
      for (let at = from + 2.6; at < from + width - 3; at += 4)
        if (roll() > .3) windows += box(at, y, 1.9, 2.8, `data-band="${band % 12}" data-height="${((ground - y) / 84).toFixed(2)}"`);
  };
  const landmarks = [95.6, 98.7, 102].map(x);
  left = 0;
  for (let band = 0; left < 340; band++) {
    const width = 11 + Math.floor(roll() * 9), middle = left + width / 2;
    let height = 18 + roll() * 34;
    if (Math.abs(middle - tower) < 21) height = 10 + roll() * 7;
    if (landmarks.some(place => Math.abs(middle - place) < 12)) height = 24;
    const top = ground - height;
    near += box(left, top, width, height);
    light(left, top, width, height, band);
    if (height > 38 && roll() > .4) // A water tank on the roof.
      near += `<path d="M${middle - 3.5} ${top - 7}h7v5h-7zM${middle - 4.3} ${top - 7}l4.3-3 4.3 3zM${middle - 3} ${top - 2}h1v2h-1zM${middle + 2} ${top - 2}h1v2h-1z"/>`;
    left += width + (roll() > .6 ? 1 : 0);
  }
  const landmark = (middle, outline) => near += `<path d="M${[...outline.map(([out, y]) => [middle - out, y]), ...outline.reverse().map(([out, y]) => [middle + out, y])].map(point => point.map(n => +n.toFixed(2)).join(" ")).join("L")}Z"/>`;
  landmark(landmarks[0], [[9, ground], [5.5, 100], [.7, 100], [.7, 84]]);
  landmark(landmarks[1], [[12, ground], [12, 126], [9, 126], [9, 104], [5, 104], [5, 92], [2, 92], [2, 82], [.8, 79], [.8, 66]]);
  landmark(landmarks[2], [[9, ground], [9, 112], [7, 112], [7, 104], [5, 93], [2.4, 86], [0, 76]]);
  light(landmarks[0] - 6, 106, 13, 58, 2);
  light(landmarks[1] - 9, 104, 18, 60, 5);
  light(landmarks[2] - 7, 112, 14, 52, 8);
  let sun = "";
  for (let row = 0; row < 13; row++) for (let column = 0; column < 29; column++) {
    const cx = column * 12 + row % 2 * 6, cy = row * 10.4;
    const r = Math.max(3.4 * (1 - Math.hypot(cx - 340, cy) / 190), 3 * (1 - Math.hypot(cx, cy - 10) / 120));
    if (r > .5) sun += dot(cx, cy, r);
  }
  const braces = each([[7.6, 5.6, 150, 132], [5.6, 4, 132, 114], [4, 2.6, 114, 98]], ([low, high, from, to]) => each([-1, 1], side => `M${tower + low * side} ${from}L${tower - high * side} ${to}`));
  const rings = each([9, 16, 23], r => `<path d="${each([-1, 1], side => `M${tower + side * r * .719} ${56 - r * .695}A${r} ${r} 0 0 ${side > 0 ? 1 : 0} ${tower + side * r * .719} ${56 + r * .695}`)}"/>`);
  const scale = each(MARKS, mark => {
    const major = mark % 4 === 0;
    return box(x(mark) - .5, 180, 1, major ? 7 : mark % 1 ? 3 : 5, major ? "" : 'opacity=".55"') + (major ? words(mark, x(mark), 196, 11, 600, centered) : "");
  });
  return `<div class="scene">${drawing(340, 208, `<defs><linearGradient id="dusk" x2="0" y2="1"><stop stop-color="#d64563"/><stop offset=".62" stop-color="#ea8a72"/><stop offset="1" stop-color="#f7c56b"/></linearGradient></defs>
    ${box(0, 0, 340, 170, 'fill="url(#dusk)"')}<g fill="#f5899a" opacity=".55">${sun}</g>${words("90.7", 98, 41, 47, 800, 'fill="#fff6e6"')}
    <g fill="#a63c56" opacity=".75">${far}</g><g fill="#24121d">${near}<path d="M${tower - 9} ${ground}L${tower - .8} 58h1.6L${tower + 9} ${ground}h-1.8L${tower} 76 ${tower - 7.2} ${ground}Z"/></g>
    <path d="${braces}" fill="none" stroke="#24121d" stroke-width="1.1"/><g fill="#ffd36e" data-windows>${windows}</g>
    <g fill="none" stroke="#fff1df" stroke-width="1.8" stroke-linecap="round" data-rings>${rings}</g>${dot(tower, 56, 3.6, "data-beacon")}
    ${box(0, 165, 340, 43, 'fill="#24121d"')}${box(0, 177, 340, 1.4, 'fill="#8d6472"')}
    <g data-pointer><g transform="translate(-17 163.5)"><path fill="#e2263f" d="M2 0H32a2 2 0 0 1 2 2V10.500a2 2 0 0 1-2 2H2a2 2 0 0 1-2-2V2A2 2 0 0 1 2 0ZM14 24.500V17L17 13.500 20 17V24.500Z"/><g fill="#ffe9b8">${each([3.5, 11, 18.5, 26], at => box(at, 3, 5, 4, 'rx=".6"'))}</g></g></g>
    <g fill="#fff1df">${scale}</g>`, 'data-tune="line"')}${press}</div>${lines()}${foot}`;
};

const pocket = () => {
  let holes = "";
  for (let row = 0; row < 13; row++) for (let column = 0; column < 12; column++) {
    const cx = 6 + column * 12 + row % 2 * 6, cy = 7 + row * 11;
    if (Math.hypot(cx - 72, cy - 73) < 70) holes += dot(cx, cy, 2.4, `data-band="${column}" data-row="${Math.abs(row - 6) / 6}"`);
  }
  const marks = each(MARKS, mark => {
    const major = mark % 4 === 0;
    return `<g transform="rotate(${(mark - 98) * 15})">${box(-.7, -61, 1.4, major ? 9 : mark % 1 ? 3.5 : 6)}${major ? words(mark, 0, -45, 10.5, 700, centered) : ""}</g>`;
  });
  return `<div class="front">${drawing(144, 146, holes, 'fill="#123c5c" data-holes')}<div class="knob">${drawing(142, 150,
    `${dot(71, 84, 65, 'fill="#2f78aa" opacity=".6"')}${dot(71, 79, 65, 'fill="#e4dbc5"')}${dot(71, 78, 64, 'fill="#fbf5e6"')}<g transform="translate(71 79)" fill="#17222c"><g data-turn>${marks}</g></g><path d="M64 2h14l-7 14Z" fill="#cf1f37"/>`, 'data-tune="round"')}${press}</div></div>${lines()}${foot}`;
};

const glass = () => {
  const scale = each(MARKS, mark => {
    const major = mark % 2 === 0, height = major ? 14 : mark % 1 ? 7 : 10;
    return box(x(mark) - .6, 56 - height, 1.2, height) + (major ? words(mark, x(mark), 29, 14, 500, centered) : "");
  }) + box(17, 61, 306, 1) + range(11, i => box(16.5 + i * 30.6, 66, 1, 6) + words(i * 10, 17 + i * 30.6, 82, 10, 400, centered));
  const meter = range(11, i => box(-.7, -71, 1.4, i % 5 ? 6 : 10, `fill="${i > 7 ? "#c9172e" : "#2a1a0c"}" transform="rotate(${i * 10 - 50})"`));
  return `${drawing(340, 112, `<defs><linearGradient id="lamp" x2="0" y2="1"><stop stop-color="#b9530f"/><stop offset=".5" stop-color="#f08f2a"/><stop offset="1" stop-color="#ffc562"/></linearGradient>
    <linearGradient id="edge"><stop stop-color="#110d0a" stop-opacity=".55"/><stop offset=".14" stop-color="#110d0a" stop-opacity="0"/><stop offset=".86" stop-color="#110d0a" stop-opacity="0"/><stop offset="1" stop-color="#110d0a" stop-opacity=".55"/></linearGradient></defs>
    ${box(0, 0, 340, 112, 'fill="#1d1611"')}<g fill="#8d7357">${scale}</g><g class="lit">${box(0, 0, 340, 112, 'fill="url(#lamp)"')}${box(0, 0, 340, 112, 'fill="url(#edge)"')}<g fill="#231003">${scale}</g></g>
    <g class="caption">${words("FM MHz", 70, 100, 11, 600)}${words("New York", 323, 100, 11, 600, 'text-anchor="end"')}</g>
    <g data-pointer>${box(-1, 0, 5, 112, 'opacity=".25"')}${box(-1.2, 0, 2.4, 112, 'fill="#d3122c"')}</g><path d="M0 0H200L128 112H0Z" fill="#fff" opacity=".05"/>`, 'data-tune="line"')}
    <div class="deck">${drawing(160, 66, `<clipPath id="face"><rect width="160" height="66" rx="7"/></clipPath><g clip-path="url(#face)">${box(0, 0, 160, 66, 'fill="#3a2d21"')}${box(0, 0, 160, 66, 'fill="#ffd894" class="lit"')}
      <g transform="translate(80 84)">${meter}<path d="M35.5-61.490A71 71 0 0 1 54.390-45.640" fill="none" stroke="#c9172e" stroke-width="2.5"/><g data-meter>${box(-.8, -74, 1.6, 74, 'fill="#1c1008"')}</g></g><ellipse cx="80" cy="66" rx="20" ry="12" fill="#1c1008"/></g>`)}${press}</div>${lines()}${foot}`;
};

const poster = () => {
  let specks = "";
  for (let row = 0; row < 23; row++) for (let column = 0; column < 27; column++) {
    const cx = column * 13 + row % 2 * 6.5, cy = row * 11.3, far = Math.hypot(cx - 226, cy - 106) / 130;
    if (far < 1 && far > .12) specks += dot(cx, cy, 2.4, `data-far="${far.toFixed(3)}"`);
  }
  const scale = each(MARKS, mark => {
    const major = mark % 4 === 0;
    return box(x(mark) - 1, 10, 2, major ? 20 : mark % 1 ? 8 : 13) + (major ? words(mark, x(mark), 41, 13, 800, centered) : "");
  });
  return `<div class="sheet">${drawing(340, 250, specks, 'class="specks" data-specks')}
    <div class="top"><span>90.7 FM, New York</span>${support}${gear}</div><a class="big" data-text="song"></a><a class="name" data-text="artist"></a><a class="record" data-text="album"></a>${press}</div>
    ${drawing(340, 54, `${box(0, 8, 340, 2)}${scale}<g data-pointer><path d="M-9 0H9V10L0 34-9 10Z" style="fill:var(--accent);stroke:var(--paper);stroke-width:2"/></g>`, 'class="ruler" data-tune="line"')}
    <div class="stubs">${each(KINDS, kind => `<div class="stub"><b>${kind[0].toUpperCase() + kind.slice(1)}</b><button type="button" data-save="${kind}">${icon(ICONS.plus, "off")}${icon(ICONS.saved, "on")}<span></span></button><span class="links">${links(kind)}</span></div>`)}</div>`;
};

const settings = () => `<div class="page"><div class="head"><span>Settings</span><button type="button" data-do="done">Done</button></div>${pictures()}
  <div class="item choice"><span>Streaming service</span>${each(["Spotify", "Apple Music"], name => `<button type="button" data-service="${name}">${name}</button>`)}</div>
  <a class="item" href="#spotify">Spotify Client ID…</a><button type="button" class="item" data-do="updates">Check for Updates…</button>
  <a class="item" href="#about">About WFUV Menu Bar</a><button type="button" class="item" data-do="quit"><span>Quit WFUV Menu Bar</span><kbd aria-hidden="true">⌘Q</kbd></button>
  <small>Unofficial. Not affiliated with WFUV, Fordham University, Spotify or Apple.</small></div>`;

// MARK: Song Poster's type and colors

const PRINTS = [["#cf1f37", "#fff3df", "#facb4f", "#241010", "#b8142b"], ["#facb4f", "#201715", "#cf1f37", "#fff3df", "#efb92f"],
  ["#6bb6e6", "#10202c", "#fff3df", "#10202c", "#54a3d6"], ["#fff0d9", "#251214", "#cf1f37", "#fff0d9", "#f8dcb6"]];
const ruler = document.createElement("canvas").getContext("2d");
const measure = (text, font) => { ruler.font = font; return ruler.measureText(text).width; };

/// Sets the title as large as it can go, one line at a time.
const setType = () => {
  const text = mac.isPlaying ? TRACK : RESTING, sum = [...TRACK.artist + TRACK.song].reduce((total, letter) => total + letter.codePointAt(0), 0);
  const print = PRINTS[mac.isPlaying ? sum % PRINTS.length : 0];
  ["--paper", "--ink", "--accent", "--on-accent", "--dots"].forEach((name, i) => panel.style.setProperty(name, print[i]));
  const title = panel.querySelector(".big"), name = panel.querySelector(".name");
  if (!title) return;
  const width = line => measure(line, '100px "League Gothic"') / 100;
  for (let size = 156; ; size -= 2) {
    const set = [];
    for (const word of text.song.toUpperCase().split(" ")) {
      const longer = set.length ? set[set.length - 1] + " " + word : word;
      if (set.length && width(longer) * size <= 306) set[set.length - 1] = longer; else set.push(word);
    }
    if (size > 22 && !(set.length * size * .86 <= 138 && set.every(line => width(line) * size <= 306))) continue;
    title.style.font = `400 ${size}px/${size * .86}px "League Gothic", sans-serif`;
    title.textContent = set.join("\n");
    break;
  }
  name.style.fontSize = Math.max(13.5, Math.min(27, 27 * 306 / measure(text.artist, '27px "Bowlby One"'))) + "px";
};

// MARK: Showing the current state

const isPanel = () => mac.look !== "basic";
let art = {};

/// Draws the chosen look from scratch. Needed only when the look changes, or on the way in or out of settings.
const build = () => {
  panel.className = "panel " + (isPanel() ? mac.look : "") + (mac.inSettings ? " set" : "");
  panel.removeAttribute("style");
  panel.innerHTML = !isPanel() ? "" : mac.inSettings ? settings() : { city, pocket, glass, poster }[mac.look]();
  const all = name => [...panel.querySelectorAll(name)];
  art = {
    windows: all("[data-windows] rect").map(e => [e, +e.dataset.band, +e.dataset.height]), rings: all("[data-rings] path"), beacon: panel.querySelector("[data-beacon]"),
    holes: all("[data-holes] circle").map(e => [e, +e.dataset.band, +e.dataset.row]), specks: all("[data-specks] circle").map(e => [e, +e.dataset.far]),
    meter: panel.querySelector("[data-meter]"), pointer: panel.querySelector("[data-pointer]"), turn: panel.querySelector("[data-turn]"),
  };
  show();
  drawMusic();
  drawPointer();
};

const show = () => {
  const { look, isPlaying, isOpen, service, saved } = mac, apple = service === "Apple Music";
  demo.classList.toggle("paused", !isPlaying);
  demo.classList.toggle("apple", apple);
  basic.hidden = !isOpen || isPanel();
  panel.hidden = !isOpen || !isPanel();
  $("toggle").setAttribute("aria-expanded", isOpen);
  $("toggle").setAttribute("aria-controls", isPanel() ? "panel" : "player");
  $("pause").firstElementChild.textContent = isPlaying ? "Pause" : "Play";
  panel.querySelector(".press")?.setAttribute("aria-label", isPlaying ? "Pause" : "Play");

  const address = kind => (apple ? "https://music.apple.com/us/search?term=" : "https://open.spotify.com/search/") + encodeURIComponent(SEARCH[kind]);
  demo.querySelectorAll("[data-open]").forEach(link => {
    link.href = address(link.dataset.open);
    link.setAttribute("aria-label", `Look up the ${link.dataset.open} on ${service}`);
  });
  panel.querySelectorAll("[data-text]").forEach(line => {
    line.textContent = (isPlaying ? TRACK : RESTING)[line.dataset.text];
    if (isPlaying) line.href = address(line.dataset.text); else line.removeAttribute("href");
  });
  panel.querySelectorAll(".stub").forEach(stub => stub.inert = !isPlaying);
  demo.querySelectorAll("[data-save]").forEach(button => {
    const kind = button.dataset.save, on = !!saved[kind], label = button.querySelector("span");
    button.setAttribute("aria-pressed", on);
    if (label) label.textContent = kind === "artist" ? (on ? "Following" : "Follow") : on ? "Saved" : "Save " + kind;
  });
  document.querySelectorAll("[data-look]").forEach(choice => choice.setAttribute("aria-pressed", choice.dataset.look === look));
  demo.querySelectorAll("[data-service]").forEach(choice => choice.setAttribute("aria-pressed", choice.dataset.service === service));
  if (look === "poster") setType();
  hush();
  wake();
};

// MARK: Movement

let needle = STATION, speed = 0, heldAt = null, isVisible = true, frame = 0, lastFrame = 0, lastDrawn = 0;
const levels = Array(12).fill(.5);
const PACE = { city: 70, pocket: 42, glass: 0, poster: 50 };

/// There's no sound here, so the levels are made up: a beat, with each band wandering around it.
const listen = (time, passed) => levels.forEach((level, band) => {
  const beat = (1 - time * 1.9 % 1) ** 2;
  const wanted = .34 + .28 * Math.sin(time * (2.1 + band * .37) + band * 1.7) * Math.sin(time * 1.3 + band) + .4 * beat * (1 - band / 18);
  levels[band] += (Math.max(.06, Math.min(1, wanted)) - level) * (1 - Math.exp(-passed * 9));
});

const drawMusic = (time = 0) => {
  const on = mac.isPlaying, level = band => !on ? 0 : calm.matches ? .6 : levels[band];
  for (const [e, band, height] of art.windows) e.style.opacity = level(band) > height ? 1 : .2;
  art.rings.forEach((e, i) => e.style.opacity = !on ? 0 : calm.matches ? .8 : .25 + .75 * Math.max(0, Math.sin(time * 3.2 - i * .9)));
  if (art.beacon) art.beacon.style.fill = on ? "#ff2f4b" : "#fff1df";
  for (const [e, band, row] of art.holes) e.setAttribute("r", (2.4 + 2.5 * Math.min(1, Math.max(0, level(band) * 1.25 - row * .8))).toFixed(2));
  for (const [e, far] of art.specks) e.setAttribute("r", (2.4 + 3.4 * (1 - far) * (.45 + .75 * level(Math.min(11, Math.floor(far * 11))))).toFixed(2));
  art.meter?.setAttribute("transform", `rotate(${(-50 + 96 * Math.min(1, level(1) * .6 + level(4) * .4)).toFixed(1)})`);
};

const drawPointer = () => {
  art.pointer?.setAttribute("transform", `translate(${x(needle).toFixed(2)})`);
  art.turn?.setAttribute("transform", `rotate(${((98 - needle) * 15).toFixed(2)})`);
};

const step = now => {
  frame = 0;
  const passed = Math.min(.033, (now - lastFrame) / 1000), home = mac.isPlaying ? STATION : PARKED;
  lastFrame = now;
  if (heldAt === null) {
    if (calm.matches) needle = home;
    else {
      speed += ((home - needle) * 29.85 - speed * 8.74) * passed;
      needle += speed * passed;
      if (Math.abs(home - needle) < .005 && Math.abs(speed) < .02) { needle = home; speed = 0; }
    }
  }
  drawPointer();
  const plays = mac.isPlaying && !calm.matches;
  if (plays && now - lastDrawn >= PACE[mac.look]) {
    listen(now / 1000, Math.min(.1, (now - lastDrawn) / 1000));
    lastDrawn = now;
    drawMusic(now / 1000);
  }
  if (plays || needle !== home) wake();
};

/// Runs only while a designed look is open, on screen, and has something moving.
const wake = () => {
  if (frame || !isVisible || !mac.isOpen || !isPanel() || mac.inSettings) return;
  frame = requestAnimationFrame(step);
};
new IntersectionObserver(([entry]) => { isVisible = entry.isIntersecting; wake(); }).observe(demo.closest(".screen"));

// Dragging a dial. It always finds its way back.
const angle = (event, area) => Math.atan2((event.clientY - area.top) / area.height * 150 - 79, (event.clientX - area.left) / area.width * 142 - 71) * 180 / Math.PI;
const tune = (event, dial) => {
  const area = dial.getBoundingClientRect(), clamp = frequency => Math.min(108, Math.max(88, frequency));
  if (dial.dataset.tune === "round") {
    const now = angle(event, area), change = ((now - heldAt + 540) % 360) - 180;
    needle = clamp(needle - change / 15);
    heldAt = now;
  } else needle = clamp(88 + ((event.clientX - area.left) / area.width * 340 - 17) / 15.3);
  speed = 0;
  drawPointer();
};
panel.addEventListener("pointerdown", event => {
  const dial = event.target.closest("[data-tune]");
  if (!dial) return;
  dial.setPointerCapture(event.pointerId);
  heldAt = angle(event, dial.getBoundingClientRect());
});
panel.addEventListener("pointermove", event => { if (heldAt !== null) tune(event, event.target.closest("[data-tune]") ?? panel.querySelector("[data-tune]")); });
for (const name of ["pointerup", "pointercancel", "lostpointercapture"]) panel.addEventListener(name, () => { heldAt = null; wake(); });

// MARK: Clicks

const play = () => {
  mac.isPlaying = !mac.isPlaying;
  show();
  drawMusic();
};
const openMenus = (chosen = null) => demo.querySelectorAll("[data-menu]").forEach(button => {
  const open = button === chosen && $(button.dataset.menu).hidden;
  $(button.dataset.menu).hidden = !open;
  button.setAttribute("aria-expanded", open);
});
const chooseLook = (look, focus) => {
  Object.assign(mac, { look, isOpen: true, inSettings: mac.inSettings && look !== "basic" });
  openMenus();
  build();
  if (focus) (panel.querySelector(`[data-look="${look}"]`) ?? $("toggle")).focus({ preventScroll: true });
};
const close = () => {
  Object.assign(mac, { isOpen: false, inSettings: false });
  build();
  $("toggle").focus({ preventScroll: true });
};
const checkForUpdates = button => {
  button.textContent = "You have the latest version";
  setTimeout(() => button.textContent = "Check for Updates…", 2000);
};
const enterSettings = inSettings => {
  mac.inSettings = inSettings;
  build();
  panel.querySelector(`[data-do="${inSettings ? "done" : "settings"}"]`).focus({ preventScroll: true });
};
const ACTIONS = { play, quit: close, settings: () => enterSettings(true), done: () => enterSettings(false), updates: checkForUpdates };

$("toggle").onclick = () => {
  Object.assign(mac, { isOpen: !mac.isOpen, inSettings: false });
  openMenus();
  build();
};
demo.addEventListener("click", async event => {
  const button = event.target.closest("button");
  if (!button || button === $("toggle")) return;
  const { do: action, save: kind, copy, service, look, menu } = button.dataset;
  if (action) ACTIONS[action](button);
  if (menu) openMenus(button);
  if (look) chooseLook(look, true);
  if (kind) { mac.saved[kind] = !mac.saved[kind]; show(); }
  if (service) { mac.service = service; openMenus(); show(); }
  if (copy) {
    try { await navigator.clipboard.writeText(button.parentElement.querySelector(`[data-open="${copy}"]`).href); } catch { return; }
    const label = button.getAttribute("aria-label");
    button.classList.add("copied");
    button.setAttribute("aria-label", "Link copied");
    setTimeout(() => { button.classList.remove("copied"); button.setAttribute("aria-label", label); }, 1500);
  }
});

// The same five pictures as the app's settings, kept in reach below the demo.
const shelf = $("shelf");
shelf.innerHTML = `<p>Pick from five looks</p>${pictures()}`;
shelf.addEventListener("click", event => {
  const choice = event.target.closest("[data-look]");
  if (choice) chooseLook(choice.dataset.look, false);
});

build();
document.fonts?.load('100px "League Gothic"').then(() => document.fonts.load('27px "Bowlby One"')).then(() => { if (mac.look === "poster") setType(); });
}

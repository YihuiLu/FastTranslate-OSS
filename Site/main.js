"use strict";

const find = selector => document.querySelector(selector);
const all = selector => document.querySelectorAll(selector);

function setupDemo() {
  const modal = find("#player");
  const video = modal.querySelector("video");
  if (!modal.showModal) return;
  let end = Infinity;
  const play = event => {
    event.preventDefault();
    const fragment = event.currentTarget.hash;
    const [start, stop] = fragment.slice(3).split(",").map(Number);
    end = stop ?? Infinity;
    modal.showModal();
    document.body.style.overflow = "hidden";
    video.currentTime = start || 0;
    video.play().catch(() => { video.controls = true; });
  };
  find("#play").onclick = play;
  find("#clip").onclick = play;
  video.ontimeupdate = () => {
    if (video.currentTime >= end - 0.3) {
      video.pause();
      if (video.currentTime >= end) video.currentTime = end - 0.2;
      end = Infinity;
    }
  };
  all(".videoLinks a").forEach(link => link.onclick = () => modal.close());
  find("#stop").onclick = () => modal.close();
  modal.onclick = event => {
    if (event.target === modal) modal.close();
  };
  modal.onclose = () => {
    document.body.style.overflow = "";
    end = Infinity;
    video.pause();
    video.currentTime = 0;
  };
}

function setupScenes() {
  const scenes = {
    meeting: ["Mac · Windows", "周五发货，还是周五到货？", "打开会议同传，同时听电脑声音和麦克风。把原话和译文逐句对照，回看日期、数量和交货条件。", "Mac 客户端截图 · 示例对话", "mac-conversation", "会议中的原文和双语字幕", "会议同传", "2.75,8"],
    media: ["Mac · Windows", "网课没字幕，也能跟上讲解", "选电脑声音，打开悬浮字幕，把字幕放到画面下方。老师讲到新概念，边听原声边看中文。", "课程和悬浮字幕示意", "course-demo", "老师演示直角，画面下方显示中英双语字幕", "视频翻译", "8,12.6"],
    talk: ["Android · Mac · Windows", "出国问路，听懂对方的回答", "打开麦克风，轮流说话。问一句「去车站走哪个出口」，把英文给对方看，再读对方回答的中文翻译。", "Android 界面 · 示例对话", "travel-demo", "车站问路对话，译文是走 B 出口", "面对面翻译", "12.6,17.3"],
    select: ["Mac · Windows", "读外文邮件，选中一句就能翻译", "在邮件或文档里划选文字，点工具条里的「翻译」，就在原文旁边看译文。也可以总结、解释、复制或朗读。", "Mac 划词气泡 · 示例邮件", "mac-select-result", "邮件选区下方的快递单号译文", "划词翻译", "17.3,21.6"]
  };
  const buttons = all("[data-view]");
  buttons.forEach(button => button.onclick = () => {
    const key = button.dataset.view;
    buttons.forEach(item => item.setAttribute("aria-pressed", item === button));
    const [devices, scene, example, sampleSource, image, alt, title, interval] = scenes[key];
    find("#clip").hash = "t=" + interval;
    find("#clip").textContent = "▶ 看" + title + "演示";
    for (const [id, text] of Object.entries({ devices, scene, example, sampleSource })) {
      find("#" + id).textContent = text;
    }
    find("#visual").dataset.mode = key;
    const img = find("#visual img");
    img.alt = alt;
    img.src = "assets/" + image + ".webp";
  });
}

function setupCalculator() {
  const range = find("#duration");
  const buttons = all("[data-min]");
  const update = () => {
    const minutes = Number(range.value);
    const price = units => minutes * units < 500 ? "不足 1 分" : "¥" + (Math.round(minutes * units / 1000) / 100).toFixed(2);
    find("#minutes").textContent = minutes + " 分钟";
    range.setAttribute("aria-valuetext", minutes + " 分钟");
    find("#mixed").value = price(53);
    find("#cloud").value = price(53 + 1980);
    buttons.forEach(item => item.setAttribute("aria-pressed", item.dataset.min === range.value));
  };
  range.oninput = update;
  buttons.forEach(item => item.onclick = () => {
    range.value = item.dataset.min;
    update();
  });
  update();
}

function setupGuide() {
  const device = new URLSearchParams(location.search).get("device");
  const fallback = /Android/i.test(navigator.userAgent) ? "android" : /Windows/i.test(navigator.userAgent) ? "win" : "mac";
  const selected = ["mac", "win", "android"].includes(device) ? device : fallback;
  all("[data-device]").forEach(el => { el.hidden = el.dataset.device !== selected; });
  find("#" + selected).setAttribute("aria-current", "page");
  const lines = [
    ["Will it arrive on Friday?", "周五能到货吗？"],
    ["It ships on Friday and arrives on Monday.", "周五发货，周一到货。"],
    ["Please send me the tracking number.", "请把快递单号发给我。"]
  ];
  let step = 0;
  find("#next").onclick = event => {
    step = (step + 1) % lines.length;
    find("#source").textContent = lines[step][0];
    find("#target").textContent = lines[step][1];
    event.currentTarget.textContent = step === lines.length - 1 ? "再看一遍 ↺" : "下一句 →";
  };
}

if (find("#player")) {
  setupDemo();
  setupScenes();
  setupCalculator();
} else {
  setupGuide();
}

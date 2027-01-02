"use strict";

const find = selector => document.querySelector(selector);
const all = selector => document.querySelectorAll(selector);

function setupDemo() {
  const modal = find("#player");
  const video = modal.querySelector("video");
  if (!modal.showModal) return;
  find("#play").onclick = event => {
    event.preventDefault();
    modal.showModal();
    document.body.style.overflow = "hidden";
    video.play().catch(() => { video.controls = true; });
  };
  find("#stop").onclick = () => modal.close();
  modal.onclick = event => {
    if (event.target === modal) modal.close();
  };
  modal.onclose = () => {
    document.body.style.overflow = "";
    video.pause();
    video.currentTime = 0;
  };
}

function setupScenes() {
  const scenes = {
    meeting: ["Mac · Windows", "周五发货，还是周五到货？", "会议中同时采集麦克风和电脑声音。原话与译文逐句对照，听到日期和数量时，随时回看确认。", "Mac 客户端截图 · 示例对话", "mac-conversation", "会议中的原文和双语字幕"],
    media: ["Mac · Windows", "没有字幕的视频，也能跟上", "选择电脑声音，打开悬浮字幕。把字幕放到画面下方，边听原声边读译文。", "Windows 悬浮字幕截图 · 背景为示意图", "windows-minimal", "视频画面上的双语悬浮字幕"],
    talk: ["Android · Mac · Windows", "当面聊，把手机放在中间", "打开麦克风，说一句，等对方看完译文再回答。谈交期、问路线，都能随时翻回上一句。", "Android 客户端截图 · 示例对话", "android-conversation", "手机上的双语对话记录"],
    select: ["Mac · Windows", "读邮件，选中一句就能翻译", "鼠标划选文字，点工具条里的「翻译」，译文就出现在原文旁边。也可以总结、解释、复制或朗读。", "Mac 划词气泡 · 示例邮件", "mac-select-result", "邮件选区下方的快递单号译文"]
  };
  const buttons = all("[data-view]");
  buttons.forEach(button => button.onclick = () => {
    const key = button.dataset.view;
    buttons.forEach(item => item.setAttribute("aria-pressed", item === button));
    const [devices, scene, example, sampleSource, image, alt] = scenes[key];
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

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
    const link = event.currentTarget;
    const source = link.href.split("#")[0];
    if (source !== video.src) video.src = source;
    const fragment = link.hash;
    const [start, stop] = fragment.slice(3).split(",").map(Number);
    end = stop ?? Infinity;
    modal.showModal();
    document.body.style.overflow = "hidden";
    video.currentTime = start || 0;
    video.play().catch(() => { video.controls = true; });
  };
  find("#play").onclick = play;
  find("#quick").onclick = play;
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
    meeting: ["Mac · Windows", "线上线下开会，都能看双语字幕", "视频会议选电脑声音和麦克风，现场开会用麦克风。对方说完就能对照原文和译文，没记住的时间和数字，会后打开记录再看。", "Mac 客户端截图 · 示例对话", "mac-conversation", "会议中的原文和双语字幕", "AI 会议同传", "5,12"],
    media: ["Mac · Windows", "网课没字幕，也能跟上讲解", "选电脑声音，打开悬浮字幕，把字幕放到画面下方。老师讲到新概念，边听原声边看中文。", "课程和悬浮字幕示意", "course-demo", "讲解土星环的网课，画面下方显示中英双语字幕", "视频即时翻译", "12,17"],
    talk: ["Android · Mac · Windows", "出国问路，听懂对方的回答", "打开麦克风，轮流说话。问一句「去车站走哪个出口」，把英文给对方看，再读对方回答的中文翻译。", "Android 界面 · 示例对话", "travel-demo", "车站问路对话，译文是走 B 出口", "面对面翻译", "17,22"],
    select: ["Mac · Windows", "读外文邮件，选中一句就能翻译", "在邮件或文档里划选文字，点工具条里的「翻译」，就在原文旁边看译文。也可以总结、解释、复制或朗读。", "Mac 划词气泡 · 示例邮件", "mac-select-result", "邮件选区下方的快递单号译文", "划词翻译", "22,27"]
  };
  const buttons = all("[data-view]");
  buttons.forEach(button => button.onclick = () => {
    const key = button.dataset.view;
    buttons.forEach(item => item.setAttribute("aria-pressed", item === button));
    const [devices, scene, example, sampleSource, image, alt, title, interval] = scenes[key];
    find("#clip").hash = "t=" + interval;
    find("#clip").textContent = "▶ 看 " + title + "演示";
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
    ["Can we meet a little later?", "我们能晚一点开会吗？"],
    ["Let’s move the meeting to 3 p.m.", "我们把会议改到下午三点吧。"],
    ["Great, I’ll update the invitation.", "好，我来更新会议邀请。"]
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

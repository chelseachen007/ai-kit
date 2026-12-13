# ego-browser 速查（截图复刻用）

前置：`ego-browser` 在 `~/.local/bin/ego-browser`，不在默认 PATH。

```bash
export PATH="$HOME/.local/bin:$PATH"
```

通道自检：`ego-browser nodejs` 里 `page.goto("https://example.com")` 后 `snapshot` 能拿到标题即正常。

## 页面操作

```bash
ego-browser nodejs <<'EOF'
const task = await taskSpace("pxr");          // taskSpace 名自己起，多任务并行时各用各的
const page = await task.page("p1");
await page.goto("URL");
// 截图（路径必须绝对路径）
await page.screenshot({ path: "/tmp/shot.png" });
// 滚动触发懒加载（页面内执行）
await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight));
await task.finish({ keep: "all" });
EOF
```

## 数据提取

ego 的 `page.evaluate(fn)` 直接注入页面内 JS 并返回结果，**不需要 sync/observation**（那是 bsk 才有的概念）。返回对象用 `JSON.stringify(...)` 包一层再 `console.log` 更稳。

```bash
# 单个元素的 computed style
ego-browser nodejs <<'EOF'
const task = await taskSpace("pxr");
const page = await task.page("p1");
const r = await page.evaluate(() => JSON.stringify((() => {
  const el = document.querySelector(".目标选择器");
  const s = window.getComputedStyle(el);
  return {
    width: s.width, height: s.height,
    padding: s.padding, margin: s.margin,
    bg: s.backgroundColor, color: s.color,
    fontSize: s.fontSize, fontFamily: s.fontFamily,
    border: s.border, borderRadius: s.borderRadius,
    display: s.display, position: s.position
  };
})()));
console.log(r);
await task.finish({ keep: "all" });
EOF
```

```bash
# 批量提取子元素 style
ego-browser nodejs <<'EOF'
const task = await taskSpace("pxr");
const page = await task.page("p1");
const r = await page.evaluate(() => JSON.stringify(Array.from(document.querySelector(".父容器").querySelectorAll("*")).map(el => {
  const s = window.getComputedStyle(el);
  return { tag: el.tagName, cls: el.className, fontSize: s.fontSize, color: s.color, bg: s.backgroundColor };
})));
console.log(r);
await task.finish({ keep: "all" });
EOF
```

大结果一次拿全（实测十几万字符），不用分块。

## 交互操作

```bash
ego-browser nodejs <<'EOF'
const task = await taskSpace("pxr");
const page = await task.page("p1");
const btn = await page.locate({ css: ".选择器" });
await btn.click();
await task.finish({ keep: "all" });
EOF
```

导航：跳转用 `page.goto("URL")`；页面内回退用 `await page.evaluate(() => history.back())`。

## 常见坑

| 现象 | 处理 |
|---|---|
| `page.evaluate` 拿不到元素 | 页面可能还在加载/懒加载，先 `page.evaluate(()=>window.scrollTo(0,document.body.scrollHeight))` 或 `await new Promise(r=>setTimeout(r,3000))` 再取 |
| 结果不是预期结构 | `page.evaluate` 返回对象需 `JSON.stringify` 后再 `console.log`，否则可能被截断 |
| `screenshot` 报无路径 | `path` 必须绝对路径 |

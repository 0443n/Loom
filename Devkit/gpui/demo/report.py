#!/usr/bin/env python3
"""Builds result.html from A/B bench runs, live window stats and git history.

Usage: report.py AB_DIR REPO_ROOT
AB_DIR holds base{1,2,3}.{txt,json} and opt{1,2,3}.{txt,json} from the
ignored benches; REPO_ROOT/result holds the videos and live-*.json.
"""
import html, json, re, statistics, subprocess, sys
from pathlib import Path

ab, root = Path(sys.argv[1]), Path(sys.argv[2])
runs = {v: [r for r in (1, 2, 3) if (ab / f"{v}{r}.txt").exists() and (ab / f"{v}{r}.json").exists()] for v in ("base", "opt")}
med = statistics.median


def scenes(v):
    out = {}
    for r in runs[v]:
        for row in json.loads((ab / f"{v}{r}.json").read_text()):
            out.setdefault(row["name"], []).append(row)
    return {k: {m: med([x[m] for x in rows]) for m in rows[0] if m != "name"} for k, rows in out.items()}


def lines(v, pattern):
    vals = []
    for r in runs[v]:
        for line in (ab / f"{v}{r}.txt").read_text().splitlines():
            m = re.search(pattern, line)
            if m:
                vals.append([float(x) for x in m.groups()])
    return [med(col) for col in zip(*vals)] if vals else None


S = {v: scenes(v) for v in runs}
P = r"p50=([\d.]+) p95=([\d.]+)"
work = []
for name, pat in [
    ("Grid of all 64 animations · 1920×1080", None),
    ("Rotation · 24 spinning groups", r"swarm rotation complete ms " + P),
    ("Color change · 192 gradients, 24 recolored", r"swarm recolor complete ms " + P),
    ("Motion · 192 moving gradients", r"swarm motion complete ms " + P),
    ("Churn · 64 opacity groups changing every frame", r"churn complete " + P),
    ("2,000 mixed items · static", r"2000 items changed=false complete ms mean=[\d.]+ " + P),
    ("2,000 mixed items · translating", r"2000 items changed=true complete ms mean=[\d.]+ " + P),
]:
    if pat is None:
        b, o = S["base"]["grid"], S["opt"]["grid"]
        work.append((name, b["complete_p50"], o["complete_p50"], b["complete_p95"], o["complete_p95"], b["over8"], o["over8"]))
    else:
        b, o = lines("base", pat), lines("opt", pat)
        work.append((name, b[0], o[0], b[1], o[1], None, None))
layer_base = [lines("base", rf"layer hz=120 changed={c} ms mean=[\d.]+ p50=([\d.]+) p95=([\d.]+)") for c in ("false", "true")]
layer_opt = [lines("opt", rf"layer hz=120 changed={c} call ms p50=([\d.]+) p95=([\d.]+) max=[\d.]+ \| drawable wait p50=([\d.]+) p95=([\d.]+) \| encode p50=([\d.]+) p95=([\d.]+) \| gpu p50=([\d.]+) p95=([\d.]+)") for c in ("false", "true")]

live = {v: json.loads((root / f"result/live-{v}.json").read_text()) for v in ("before", "after")}


def git(*args):
    return subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, check=True).stdout


def f(x, d=3):
    return "—" if x is None else f"{x:.{d}f}"


def speed(b, o):
    return f"<strong>{b / o:.1f}×</strong>" if b and o and b / o >= 1.15 else ("≈" if b and o and b / o > 0.87 else f"{b / o:.2f}×")


e = html.escape
grid_b, grid_o = S["base"]["grid"], S["opt"]["grid"]
fps_b = live["before"]["frames"] / live["before"]["seconds"]
fps_a = live["after"]["frames"] / live["after"]["seconds"]
scene_rows = sorted(((k, S["base"][k], S["opt"][k]) for k in S["base"] if k != "grid"), key=lambda r: -r[1]["complete_p50"])
scene_b_total = sum(r[1]["complete_p50"] for r in scene_rows)
scene_o_total = sum(r[2]["complete_p50"] for r in scene_rows)

commits = [c.split(" ", 1) for c in git("log", "--reverse", "--format=%h %s", "fc045d40..HEAD").splitlines()]
RENDERER = ["Devkit/gpui/src/v2/paint.rs", "Devkit/gpui/src/v2/paint", "Devkit/gpui/src/v2/mod.rs", "Devkit/gpui/src/paths.rs", "Devkit/gpui/Cargo.toml", "Devkit/gpui/demo/main.swift", "Devkit/gpui/demo/build.sh", "Devkit/gpui/demo/Demo.h"]
EXPLAIN = {
    "Reuse gradient textures": "Previous pass, recovered after main was reset: gradient bitmaps keyed by normalized geometry; rotating groups kept their unwarped CPU pixels.",
    "Composite isolated": "Rotated, faded, rounded and masked groups render into private Metal textures on the frame's own queue and are composited by a custom MSL pass (affine corners, opacity, rounded-rect coverage, mask). No more waitUntilCompleted, CPU readback, tiny-skia warp or re-upload. Gradients whose stops change are evaluated per pixel by a shader; stable ones become instanced atlas sprites.",
    "Reuse built GPUI paths": "Tessellated and binned paths are reused while commands, style, transform and clip are unchanged. Entries own their command buffer so addresses in keys cannot be recycled.",
    "Split the GPUI layer benchmark": "The CAMetalLayer benchmark now separates drawable wait, CPU encode and GPU time through GPUI's FrameEvent observer, instead of one wall-clock number dominated by vsync throttling.",
    "Pack GPUI groups": "Groups whose children change every frame share 2048 px scratch pages rendered in one pass each, instead of one command buffer, render pass and 2 MiB instance buffer per group. Groups seen twice get their own cached texture with a transparent border, so both paths filter edges identically. Adds the live demo window.",
    "Add 64 animated GPUI scenes": "The 64-animation harness (built by a subagent): scenes, grid and single-scene benches, an opacity check and a headless video export.",
    "Keep GPUI caches across": "A path or image upload used to reset every cache for the frame, so any scene that re-uploads a path re-rendered everything. Keys already name resources by handle and generation, so the reset is gone. Cache maps hash with a multiply-rotate hash instead of SipHash; the custom shader source is minified because GPUI hashes it on every draw.",
    "Give nested GPUI groups": "Scratch pages carry a nesting depth and render deepest first, so groups changing inside other changing groups share a pass per depth instead of a command buffer each.",
    "Render the GPUI demo": "Live demo host renders on its own thread paced by the drawable queue; result.html and media.",
}


def explain(subject):
    return next((v for k, v in EXPLAIN.items() if subject.startswith(k)), "")


def diff(h):
    files = [p for p in RENDERER if git("diff", "--stat", f"{h}~1", h, "--", p).strip()]
    if not files:
        return ""
    text = git("diff", "--no-color", "-U2", f"{h}~1", h, "--", *files)
    if len(text) > 60000:
        text = text[:60000] + "\n… (truncated)"
    rows = []
    for line in text.splitlines():
        cls = "a" if line.startswith("+") and not line.startswith("+++") else "d" if line.startswith("-") and not line.startswith("---") else "h" if line.startswith("@@") or line.startswith("diff ") else ""
        rows.append(f'<span class="{cls}">{e(line)}</span>' if cls else e(line))
    return "<details><summary>Show renderer diff</summary><pre class=diff>" + "\n".join(rows) + "</pre></details>"


def stat(h):
    return e(git("diff", "--shortstat", f"{h}~1", h).strip())


L = live
out = f"""<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Loom · GPUI animation performance</title>
<style>
body{{margin:4vw auto;padding:0 4vw;max-width:1200px;background:#0e1219;color:#eef1f7;font:16px/1.55 system-ui}}
h1{{font-size:clamp(32px,5vw,56px);line-height:1.08;margin:.3em 0}}
h2{{margin:2.2em 0 .6em;font-size:24px}} h3{{margin:1.4em 0 .4em}}
small,strong,summary{{color:#74e7c4}} small{{font-weight:700;letter-spacing:.13em}}
p,li{{color:#c2cada;max-width:86ch}}
table{{width:100%;border-collapse:collapse;white-space:nowrap;font-variant-numeric:tabular-nums;font-size:14px}}
th,td{{padding:8px 9px;border-bottom:1px solid #2a3343;text-align:right}}
td:first-child,th:first-child{{text-align:left}} th{{color:#a5b6d0;font-size:13px}}
section{{overflow:auto}}
.kpis{{display:grid;grid-template-columns:repeat(auto-fit,minmax(210px,1fr));gap:14px;margin:24px 0}}
.kpi{{background:#161c27;border-radius:12px;padding:16px 18px}} .kpi b{{display:block;font-size:30px;color:#fff}} .kpi span{{color:#9fb0c8;font-size:14px}}
video,img{{display:block;width:100%;border-radius:10px;background:#1a2130}}
.two{{display:grid;grid-template-columns:1fr 1fr;gap:14px}} .two figure{{margin:0}} figcaption{{color:#9fb0c8;font-size:14px;padding-top:6px}}
.tasks li{{list-style:none;margin:.2em 0}} .tasks li:before{{content:"✓ ";color:#74e7c4;font-weight:700}} .tasks li.todo:before{{content:"○ ";color:#e6b86a}}
pre{{background:#161c27;padding:14px;overflow:auto;font-size:12px;line-height:1.45;border-radius:8px}}
pre.diff span.a{{color:#7ee2a8}} pre.diff span.d{{color:#ff8f8f}} pre.diff span.h{{color:#8fb4ff}}
summary{{cursor:pointer}} code{{color:#ffd88a}}
.commit{{border-left:3px solid #2f6f60;padding:2px 0 2px 14px;margin:18px 0}}
</style>
<small>LOOM / GPUI · METAL · APPLE M6 · BRANCH gpui-perf</small>
<h1>GPUI animation: {grid_b['complete_p50'] / grid_o['complete_p50']:.0f}× faster frames, {fps_a / fps_b:.0f}× more live fps on 64 animations</h1>
<p>The renderer under <code>Devkit/gpui</code> now keeps every animation frame on the GPU. Groups no longer round-trip through the CPU, gradients no longer rasterize when they change, and groups changing every frame share batched render passes. The baseline is branch <code>gpui-perf-baseline</code>: origin/main fc045d40, plus the previous pass f4727ffa (gradient bitmap caching and retained rotation pixels), plus the same 64 scenes and measurement-only hooks. Plain main, without f4727ffa, is slower still on gradients and rotation. Below are headless A/B measurements, live window recordings of both builds, and the exact headless renders.</p>
<div class=kpis>
<div class=kpi><b>{grid_b['complete_p50']:.1f} → {grid_o['complete_p50']:.2f} ms</b><span>64-animation grid, frame time p50 (1920×1080)</span></div>
<div class=kpi><b>{int(grid_b['over8'])} → {int(grid_o['over8'])} / 300</b><span>grid frames over the 8.33 ms (120 Hz) budget, median run (all runs below)</span></div>
<div class=kpi><b>{fps_b:.0f} → {fps_a:.0f} fps</b><span>live window, 3200×1800 px on a 160 Hz display</span></div>
<div class=kpi><b>{scene_b_total:.0f} → {scene_o_total:.1f} ms</b><span>sum of 64 single-scene p50 times (480×270 @2x)</span></div>
</div>

<h2>Proof · recordings</h2>
<figure style="margin:0"><video src="result/gpui-live-compare.mp4" controls muted loop playsinline poster="result/gpui-live-after.jpg"></video>
<figcaption><b>Left: before</b> (baseline renderer, {fps_b:.1f} fps). <b>Right: after</b> ({fps_a:.0f} fps). Both are screen recordings of the same demo window, rendering all 64 animations live through <code>loom_gpui_v2</code> on a CAMetalLayer at 3200×1800 px. macOS <code>screencapture</code> records at most about 60 fps, so the right side shows a 60 fps sample of a {fps_a:.0f} fps render.</figcaption></figure>
<div class=two style="margin-top:14px">
<figure><video src="result/gpui-live-after.mp4" controls muted loop playsinline poster="result/gpui-live-after.jpg"></video><figcaption>After: live window recording, full size.</figcaption></figure>
<figure><video src="result/gpui-64-render.mp4" controls muted loop playsinline></video><figcaption>After: exact renderer output, 600 frames at 60 fps (1920×1080 headless readback, encoded with x264).</figcaption></figure>
</div>

<h2>Task list</h2>
<ul class=tasks>
<li>Fetch and find the GPUI work. It lives on main (<code>Devkit/gpui</code>), with GPUI pinned to the TelegramMessenger fork's <code>telegram</code> branch at bcd47f42. Work branch: <code>gpui-perf</code>, from origin/main fc045d40.</li>
<li>Recover the previous optimization pass (f4727ffa), which a reset of main to origin/main had dropped</li>
<li>Build 64 complex animation scenes, a bench, a video export and an opacity test (subagent)</li>
<li>Measure the baseline renderer (<code>gpui-perf-baseline</code>) with the same scenes. Grid: {grid_b['complete_p50']:.1f} ms p50, every frame over budget.</li>
<li>Composite isolated groups on the GPU with a custom Metal pass, with no CPU readback, warp or upload</li>
<li>Evaluate changing gradients in a shader; stable ones become instanced sprites</li>
<li>Cache built paths</li>
<li>Batch groups that change every frame into shared scratch pages, leveled by nesting depth</li>
<li>Stop resetting every cache on resource uploads; faster key hashing</li>
<li>Split layer timing into drawable wait, encode and GPU time</li>
<li>Live demo window driven by the real CAMetalLayer path; record before and after</li>
<li>Check correctness with regression tests, warm-versus-cold equality, and pixel parity against the baseline</li>
<li>Commit on <code>gpui-perf</code> without pushing</li>
<li class=todo>Next: render through CAMetalDisplayLink, which needs a GPUI fork change to accept a provided drawable. This would remove windowed present jitter (see Caveats).</li>
<li class=todo>Next: translation-invariant path tiles, so moving stroked paths skip re-binning. This needs a fork API to offset PathTiles.</li>
</ul>

<h2>Before → after · milliseconds</h2>
<p>Headless A/B medians of {len(runs['base'])} alternating runs per build on the same machine. "Complete" means display-list preparation through Metal command completion. Lower is better. Other workloads were running during measurement; the individual grid runs below show the spread.</p>
<section><table>
<tr><th>Workload</th><th>p50 before → after</th><th>Speedup</th><th>p95 before → after</th><th>Over 8.33 ms</th></tr>
"""
for name, b50, o50, b95, o95, bo, oo in work:
    out += f"<tr><td>{e(name)}</td><td>{f(b50)} → {f(o50)}</td><td>{speed(b50, o50)}</td><td>{f(b95)} → {f(o95)}</td><td>{'—' if bo is None else f'{int(bo)} → {int(oo)}'}</td></tr>\n"
out += "</table></section>\n"
out += "<h3>Every grid run</h3><section><table><tr><th>Run</th><th>Before p50 / p95 / over 8.33 ms</th><th>After p50 / p95 / over 8.33 ms</th></tr>\n"
for r in sorted(set(runs["base"]) & set(runs["opt"])):
    row = []
    for v in ("base", "opt"):
        g = next(x for x in json.loads((ab / f"{v}{r}.json").read_text()) if x["name"] == "grid")
        row.append(f"{g['complete_p50']:.2f} / {g['complete_p95']:.2f} / {int(g['over8'])}")
    out += f"<tr><td>{r}</td><td>{row[0]}</td><td>{row[1]}</td></tr>\n"
out += "</table></section>\n"
out += f"""<h3>Live window · 3200×1800 px · 160 Hz</h3>
<section><table>
<tr><th>Metric</th><th>Before</th><th>After</th></tr>
<tr><td>Frames rendered in {L['after']['seconds']:.0f} s</td><td>{L['before']['frames']}</td><td>{L['after']['frames']}</td></tr>
<tr><td>Frames per second</td><td>{fps_b:.1f}</td><td><strong>{fps_a:.1f}</strong></td></tr>
<tr><td>Call time p50 / p95 (prepare, wait for drawable, encode)</td><td>{f(L['before']['call_ms']['p50'],1)} / {f(L['before']['call_ms']['p95'],1)}</td><td>{f(L['after']['call_ms']['p50'],2)} / {f(L['after']['call_ms']['p95'],2)}</td></tr>
<tr><td>CPU time p50: call minus drawable wait</td><td>{f(L['before']['call_ms']['p50'] - L['before']['drawable_wait_ms']['p50'],1)}</td><td>{f(L['after']['call_ms']['p50'] - L['after']['drawable_wait_ms']['p50'],2)}</td></tr>
<tr><td>GPU time p50 / p95</td><td>{f(L['before']['gpu_ms']['p50'])} / {f(L['before']['gpu_ms']['p95'])}</td><td>{f(L['after']['gpu_ms']['p50'])} / {f(L['after']['gpu_ms']['p95'])}</td></tr>
<tr><td>Present interval p50</td><td>{f(L['before']['present_interval_ms']['p50'],1)}</td><td>{f(L['after']['present_interval_ms']['p50'],2)}</td></tr>
<tr><td>Drawables never presented</td><td>{L['before'].get('dropped_drawables', '—')}</td><td>{L['after'].get('dropped_drawables', '—')}</td></tr>
<tr><td>Presents later than 1.5 refreshes</td><td>{L['before']['late_presents']} of {L['before']['frames']}</td><td>{L['after']['late_presents']} of {L['after']['frames']}</td></tr>
</table></section>
<h3>Layer benchmark · 2,000 items · 120 Hz paced</h3>
<p>The baseline reports only wall-clock time per <code>loom_gpui_v2</code> call. After the change, the call splits into drawable wait, encode and GPU time. Nearly all of the about 8 ms is waiting for the window-less layer's next drawable, which is vsync throttling rather than render cost. This workload has no isolated groups, so it was already fast.</p>
<section><table><tr><th>Changed</th><th>Before call p50 / p95</th><th>After call p50 / p95</th><th>Drawable wait p50</th><th>Encode p50</th><th>GPU p50 / p95</th></tr>
"""
for c, b, o in zip(("static", "translating"), layer_base, layer_opt):
    out += f"<tr><td>{c}</td><td>{f(b[0])} / {f(b[1])}</td><td>{f(o[0])} / {f(o[1])}</td><td>{f(o[2])}</td><td>{f(o[4])}</td><td>{f(o[6])} / {f(o[7])}</td></tr>\n"
out += "</table></section>\n"

out += """<h3>All 64 animations, one at a time · 480×270 @2x · complete ms</h3>
<p>Each scene sits in a rounded clip with an opaque background, so even the simplest one pays for one isolated group. Sorted by baseline p50.</p>
<section><table><tr><th>#</th><th>Scene</th><th>p50 before → after</th><th>Speedup</th><th>p95 before → after</th><th>Worst before → after</th></tr>
"""
order = {r["name"]: i for i, r in enumerate(json.loads((ab / f"base{runs['base'][0]}.json").read_text()))}
for name, b, o in scene_rows:
    out += f"<tr><td>{order.get(name, 0)}</td><td>{e(name.replace('_', ' '))}</td><td>{f(b['complete_p50'])} → {f(o['complete_p50'])}</td><td>{speed(b['complete_p50'], o['complete_p50'])}</td><td>{f(b['complete_p95'])} → {f(o['complete_p95'])}</td><td>{f(b['complete_max'])} → {f(o['complete_max'])}</td></tr>\n"
out += "</table></section>\n"

out += """<h2>Changes</h2>
<p>All renderer changes are in <code>Devkit/gpui/src</code>, and new shaders are compiled at runtime through the fork's custom pass API. The GPUI fork and its pinned revision are unchanged, so nothing needs a fork push. <code>objc2-metal</code> moved from dev-dependencies to dependencies; <code>Cargo.lock</code> is unchanged.</p>
"""
head = git("rev-parse", "--short", "HEAD").strip()
for h, s in commits:
    label = "this commit" if h == head else h
    out += f'<div class=commit><b>{e(label)}</b> {e(s)}<br><span style="color:#8d9bb0;font-size:13px">{stat(h)}</span><p>{e(explain(s))}</p>{diff(h)}</div>\n'

out += f"""<h2>How a frame works now</h2>
<ul>
<li><b>Isolated groups</b> (rotation, skew or non-uniform scale, opacity over several children, rounded clips over mixed children, masks) render into a private Metal texture through <code>render_scene</code> on the same command queue as the frame, then draw as a custom pass. The pass takes 4 projected corners, opacity, a rounded-rect SDF and an optional mask texture. Only the projection changes when a group rotates or fades, so its texture is reused.</li>
<li><b>Groups changing every frame</b> pack into 2048 px scratch pages through a shelf allocator with 2 px transparent gutters. Each page renders in one pass. Pages are leveled by nesting depth and rendered deepest first. A group that keeps its children for a second frame moves to a cached texture of its own, and its targets return to a size-keyed pool.</li>
<li><b>Gradients</b>: linear (diagonal, more than 2 stops), radial and sweep gradients whose parameters change are evaluated per pixel by a shader of up to {(1023 - 13) // 5} stops. Gradients stable since the previous frame rasterize once, within a 256k-pixel-per-frame budget, and draw as instanced atlas sprites.</li>
<li><b>Paths</b> reuse their binned tiles until commands, style, transform or clip change.</li>
</ul>

<h2>Validation</h2>
<ul>
<li><code>cargo test --release</code>: 18 tests pass. New tests cover:
 <ul>
 <li>Rotation reuses one texture and keeps draw order between overlapping quads.</li>
 <li>Changing gradients use the shader while stable ones use bitmaps.</li>
 <li>Nested changing groups depend on deepest-first page order (verified to fail without the sort).</li>
 <li>Paths re-uploaded with a new generation draw the new shape.</li>
 <li>Every one of the 64 scenes renders opaque and non-empty at two times.</li>
 </ul>
 Warm-versus-cold renders are byte-identical for groups. Gradients may switch between shader and bitmap, so they are compared within 2 levels on 99% of pixels.</li>
<li>Pixel parity with the baseline renderer on the full grid at t = 3 s: <b>88.7% of pixels identical, 99.1% within 2 levels, PSNR 40.7 dB</b>. The differences are edge filtering: GPU bilinear rotation versus tiny-skia warp, and exact shader evaluation versus resampled gradient bitmaps.</li>
</ul>
<div class=two><figure><img src="result/grid-before.jpg" alt="Baseline grid at 3 s"><figcaption>Before, t = 3 s</figcaption></figure><figure><img src="result/grid-after.jpg" alt="Optimized grid at 3 s"><figcaption>After, t = 3 s</figcaption></figure></div>
<figure style="margin:14px 0 0"><img src="result/grid-diff-x8.jpg" alt="Difference ×8" style="max-width:600px"><figcaption>Absolute difference ×8: only edges of rotated content and gradient seams differ.</figcaption></figure>

<h2>Caveats</h2>
<ul>
<li><b>Present jitter.</b> In the live window about {100 * L['after']['late_presents'] / L['after']['frames']:.0f}% of presents land one 160 Hz refresh late. A control run of a single trivial scene showed a similar rate (6%), while renderer CPU plus GPU time is about 3 ms of the 6.25 ms budget. The jitter comes from windowed drawable pacing (<code>nextDrawable</code> blocking), not render cost. Removing it needs CAMetalDisplayLink, or a fork change that lets <code>draw</code> take a provided drawable.</li>
<li><b>Live timing.</b> <code>call_ms</code> covers preparing, waiting for a drawable and encoding. It excludes building the display list, which is the app's work, not the renderer's. The host animates each frame to its predicted present time (last present plus whole refreshes), so drawable waits do not shift motion.</li>
<li><b>Recording limits.</b> Screen recordings run at about 60 fps, and their timing includes the recorder's own load. Exact frames are in the headless video.</li>
<li><b>Toolchain workaround.</b> The machine lacks the Metal toolchain, so builds pass <code>GPUI_SHADERS_DIR</code> with the shader library compiled from the pinned fork revision. Custom pass shaders compile at runtime.</li>
<li><b>Background noise.</b> Other workloads were running during measurement. The A/B runs alternate builds to share that noise.</li>
</ul>

<h2>Reproduce on macOS</h2>
<pre>git switch gpui-perf
cd Devkit/gpui
export GPUI_SHADERS_DIR=/path/to/dir/with/shaders.metallib   # only without the Metal toolchain
cargo test --release --locked -- --test-threads=1
cargo test --release --locked -- --ignored --nocapture --test-threads=1 demo_bench animation_swarm churn_bench studio_2000
LOOM_GPUI_BENCH_HZ=120 cargo test --release --locked -- --ignored --nocapture studio_layer_2000
LOOM_GPUI_VIDEO=target/demo.mp4 cargo test --release --locked -- --ignored --nocapture demo_video
sh demo/build.sh &amp;&amp; target/LoomGPUIDemo 16 live.json live.mov    # live window, optional recording
python3 demo/report.py AB_DIR ../..                                   # regenerate this page</pre>
<p>For the "before" numbers, run the same commands on branch <code>gpui-perf-baseline</code>. Its 30c86970 holds the baseline renderer plus the scenes, and its 86bacc47 adds the churn bench, the <code>demo</code> feature and the live window. Neither commit changes the renderer.</p>

<details><summary>Previous pass (f4727ffa), kept for history</summary>
<p>That pass cached gradient bitmaps by normalized geometry (moving gradients 3.248 → 0.228 ms p50) and kept the unwarped CPU pixels of rotating groups (6.143 → 2.073 ms). This pass replaces the rotation path with GPU compositing: about 0.21 ms in the A/B above.</p></details>
</html>
"""
(root / "result.html").write_text(out)
print("wrote", root / "result.html")

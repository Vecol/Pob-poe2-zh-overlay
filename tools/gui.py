"""A small window for the overlay's everyday chores: where the game and the font live, what
version is pinned versus what upstream has, and the glyph atlases' rebuild.

    gui.py
    gui.pyw at the repository root is the same thing for double-clicking: Windows opens .pyw
    with pythonw, so there is no console behind the window.

The window only orchestrates what the command-line tools already do: the game folder lands in
build/game.txt, where env.find_game looks anyway; the fetch runs tools/fetch_pob.py; the atlas
rebuild runs build_zh's step 4 with the chosen font. The PoB folder itself is not chosen here:
fetch_pob.py puts the release in pob/ and POB_ZH_APP moves it (see the README), so the window
just shows where it resolved to. Every task runs on a thread of its own, one at a time, and
talks to the widgets through a queue the window drains; the log pane collects what happened.
"""

import json
import os
import queue
import re
import subprocess
import sys
import threading
import urllib.request
from pathlib import Path

try:
    import tkinter as tk
    from tkinter import filedialog, scrolledtext, ttk
except ImportError:
    print("The window needs tkinter, which the python.org Windows installer has on by default.")
    raise SystemExit(1)

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS))  # -I leaves the folder of the script out of sys.path
import env  # noqa: E402
import fetch_pob  # noqa: E402
import version  # noqa: E402

LATEST_URL = "https://api.github.com/repos/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases/latest"


def tag_numbers(tag):
    """A release tag as the list of numbers in it: v0.28.1 -> [0, 28, 1]."""
    return [int(n) for n in re.findall(r"\d+", tag or "")] or [0]


def tag_newer(a, b):
    """True when release tag a names a higher version than tag b."""
    left, right = tag_numbers(a), tag_numbers(b)
    width = max(len(left), len(right))
    left += [0] * (width - len(left))
    right += [0] * (width - len(right))
    return left > right


def pob_version(root):
    """The release's own word of its version: the VERSION[x.y.z] line changelog.txt opens with."""
    try:
        first = (root / "changelog.txt").read_text(encoding="utf-8", errors="replace").splitlines()[0]
    except (OSError, IndexError):
        return None
    found = re.search(r"VERSION\[([^\]]+)\]", first)
    return found.group(1) if found else None


class Row:
    """One folder row's widgets, and the verdict line under them: status() writes it, green when
    the folder or the font is good, red when it is not."""

    def __init__(self, entry, browse, verdict):
        self.entry = entry
        self.browse = browse
        self.verdict = verdict

    def status(self, text, ok=True):
        self.verdict.configure(text=text, foreground="#1a7f37" if ok else "#c62828")


class Window:
    """The window itself: three folder rows, the version cells, the action buttons, the log."""

    def __init__(self, root):
        self.root = root
        root.title("PoB 汉化工具 " + version.name())
        self.tasks = queue.Queue()  # (kind, text) from the task threads; drained in pump()
        self.busy = False
        # The log exists before anything that wants to write into it (the font row's preface
        # does already); it is packed after the grid, so it stays below the rows.
        self.log = scrolledtext.ScrolledText(root, height=14, state="disabled", font=("Consolas", 9))

        grid = ttk.Frame(root, padding=10)
        grid.pack(fill="x")
        grid.columnconfigure(1, weight=1)

        self.game = self.row(grid, 0, "游戏目录")
        self.game.entry.insert(0, self.remembered_game())
        self.game.entry.bind("<FocusOut>", lambda _: self.check_game())
        self.game.browse.configure(command=self.browse_game)
        self.detect = ttk.Button(grid, text="自动检测", command=self.detect_game)
        self.detect.grid(row=0, column=5, padx=(4, 0))

        self.app = self.row(grid, 2, "PoB 目录")
        self.app.entry.insert(0, str(env.ROOT))
        self.app.entry.bind("<FocusOut>", lambda _: self.check_app())
        self.app.browse.configure(command=self.browse_app)
        if os.environ.get("POB_ZH_APP"):
            self.app.status(text="POB_ZH_APP 优先于这里的目录", ok=True)

        self.font = self.row(grid, 4, "字体文件")
        self.font.browse.configure(command=self.browse_font)
        self.font.entry.bind("<FocusOut>", lambda _: self.check_font())
        # The atlases bake from the font this row holds, so their button sits beside it, the way
        # the game row carries its own 自动检测.
        self.atlas = ttk.Button(grid, text="重建字库", command=self.rebuild_atlases)
        self.atlas.grid(row=4, column=5, padx=(4, 0))
        try:
            font, note = env.pick_font(None)
            self.font.entry.insert(0, str(font))
            self.font.status(text="OK", ok=True)
            if "(" in note:  # pick_font explains itself only when the first choice was missing
                self.log_line(note)
        except env.Missing as err:
            self.font.status(text="未找到", ok=False)
            self.log_line(str(err))

        versions = ttk.Frame(grid)
        versions.grid(row=6, column=0, columnspan=5, sticky="we", pady=(8, 0))
        self.pinned = self.version_cell(versions, 0, "钉住的版本", fetch_pob.RELEASE_TAG)
        self.local = self.version_cell(versions, 1, "本地 pob", self.local_version_text())
        self.latest = self.version_cell(versions, 2, "上游最新", "尚未检查")
        self.release = self.version_cell(versions, 3, "游戏", "未检测")
        self.check = ttk.Button(versions, text="检查更新", command=self.check_versions, width=10)
        self.check.grid(row=0, column=4, rowspan=2, padx=(8, 0), sticky="ew")

        actions = ttk.Frame(grid)
        actions.grid(row=7, column=0, columnspan=5, sticky="we", pady=(8, 0))
        self.fetch = ttk.Button(actions, text="获取发行版", command=self.fetch_release, width=14)
        self.fetch.pack(side="left")
        self.extract = ttk.Button(actions, text="提取游戏数据", command=self.extract_game_data, width=14)
        self.extract.pack(side="left", padx=(8, 0))
        self.full = ttk.Button(actions, text="完整重建", command=self.rebuild_all, width=12)
        self.full.pack(side="left", padx=(8, 0))

        self.log.pack(fill="both", expand=True, padx=10, pady=(4, 10))

        # The launch stands alone at the bottom: the daily action, under everything, wide.
        bottom = ttk.Frame(root)
        bottom.pack(fill="x", padx=10, pady=(0, 10))
        self.start = ttk.Button(bottom, text="启动", command=self.launch_game)
        self.start.pack(fill="x", ipady=3)

        self.buttons = [self.game.browse, self.detect, self.font.browse, self.check, self.start, self.fetch, self.extract, self.full, self.atlas]
        self.check_game()
        self.check_font()
        self.root.after(100, self.pump)

    def row(self, grid, row, name):
        """One folder row: its name, an entry, a browse button, and the verdict under them."""
        ttk.Label(grid, text=name).grid(row=row, column=0, sticky="w", pady=2)
        entry = ttk.Entry(grid, width=64)
        entry.grid(row=row, column=1, columnspan=3, sticky="we", pady=2)
        browse = ttk.Button(grid, text="浏览…", width=8)
        browse.grid(row=row, column=4, padx=(4, 0))
        verdict = ttk.Label(grid, text="")
        verdict.grid(row=row + 1, column=1, columnspan=4, sticky="w")
        return Row(entry, browse, verdict)

    def version_cell(self, frame, column, name, value):
        ttk.Label(frame, text=name, foreground="#666666").grid(row=0, column=column, padx=(0, 12), sticky="w")
        text = ttk.Label(frame, text=value)
        text.grid(row=1, column=column, padx=(0, 12), sticky="w")
        return text

    # --- the folder rows ----------------------------------------------------
    def remembered_game(self):
        """The folder the last run used, if it still holds the game's bundle index."""
        if (env.BUILD / "game.txt").is_file():
            folder = Path((env.BUILD / "game.txt").read_text(encoding="utf-8").strip())
            if env.holds_index(folder):
                return str(folder)
        return ""

    def browse_game(self):
        folder = filedialog.askdirectory(title="选择游戏安装目录或它的 Bundles2 目录")
        if folder:
            self.game.entry.delete(0, "end")
            self.game.entry.insert(0, folder)
            self.check_game()

    def browse_app(self):
        folder = filedialog.askdirectory(title="选择 Path of Building 的目录（空的也行，获取发行版会装到这里）", initialdir=str(env.ROOT))
        if folder:
            self.app.entry.delete(0, "end")
            self.app.entry.insert(0, folder)
            self.check_app()

    def check_app(self):
        """The picked folder becomes the release's home on the spot, and is remembered in
        build/app.txt, which env.py, LaunchZh.lua and LaunchZh.cmd all read after POB_ZH_APP;
        the tools the window starts run as subprocesses and re-read the file themselves. With
        POB_ZH_APP set the variable wins, and the pick is neither applied nor remembered."""
        folder = self.app.entry.get().strip()
        if not folder:
            self.app.status(text="")
            return
        if os.environ.get("POB_ZH_APP"):
            self.app.status(text="POB_ZH_APP 优先于这里的目录", ok=True)
            return
        path = Path(folder)
        if not path.is_dir():
            self.app.status(text="目录不存在", ok=False)
            return
        env.ROOT = path
        env.BUILD.mkdir(parents=True, exist_ok=True)
        (env.BUILD / "app.txt").write_text(folder, encoding="utf-8", newline="\n")
        installed = "发行版已装" if fetch_pob.is_unpacked(path) else "还没有发行版：点“获取发行版”装到这里"
        self.app.status(text=f"OK，已记到 build\\app.txt（{installed}）", ok=True)
        self.local.configure(text=self.local_version_text())

    def detect_game(self):
        try:
            folder = env.find_game(self.game.entry.get().strip() or None)
        except env.Missing as err:
            self.log_line(str(err))
            self.game.status(text="未找到", ok=False)
            return
        self.game.entry.delete(0, "end")
        self.game.entry.insert(0, str(folder))
        self.check_game()

    def check_game(self):
        """A picked folder counts when the game's bundle index is in it; a good one is remembered
        the way the command-line tools remember theirs, and its patch number is read beside it."""
        folder = self.game.entry.get().strip()
        if not folder:
            self.game.status(text="")
            self.release.configure(text="未检测")
            return
        if env.holds_index(Path(folder)):
            env.BUILD.mkdir(parents=True, exist_ok=True)
            (env.BUILD / "game.txt").write_text(folder, encoding="utf-8", newline="\n")
            self.game.status(text="OK，已记到 build\\game.txt", ok=True)
            self.release.configure(text=env.game_version(Path(folder)) or "版本未知")
            self.warn_stale_data(Path(folder))
        else:
            self.game.status(text="这里没有 _.index.bin（游戏目录或它的 Bundles2）", ok=False)
            self.release.configure(text="未检测")

    def warn_stale_data(self, folder):
        """A note in the log when the extracted data is older than the game's bundles, or missing."""
        root = env.game_root(folder)
        index = root / "Bundles2" / "_.index.bin"
        if not index.is_file():
            index = folder / "_.index.bin"
        if not env.GAMEDATA.is_dir():
            self.log_line("build/gamedata 还没有：游戏数据未提取过。")
        elif env.GAMEDATA.stat().st_mtime < index.stat().st_mtime:
            self.log_line("游戏比 build/gamedata 新：点“提取游戏数据”或“完整重建”重新提取。")

    def browse_font(self):
        font = filedialog.askopenfilename(
            title="选择字库文件",
            filetypes=(("字体", "*.otf *.ttf *.ttc"), ("所有文件", "*.*")),
        )
        if font:
            self.font.entry.delete(0, "end")
            self.font.entry.insert(0, font)
            self.check_font()

    def check_font(self):
        font = self.font.entry.get().strip()
        if not font:
            self.font.status(text="")
            return
        self.font.status(text="OK" if Path(font).is_file() else "文件不存在", ok=Path(font).is_file())

    def local_version_text(self):
        if not fetch_pob.is_unpacked(env.ROOT):
            return "未安装"
        return pob_version(env.ROOT) or "已安装，版本未知"

    # --- the tasks ----------------------------------------------------------
    def launch_game(self):
        """The program starts here and runs on its own: one Popen, nothing waited for, the
        window stays usable while the game is up."""
        exe = env.ROOT / env.LAUNCHER
        if not (exe.is_file() and fetch_pob.is_unpacked(env.ROOT)):
            self.log_line(f"{env.ROOT} 里还没有 Path of Building：先点“获取发行版”。")
            return
        subprocess.Popen([str(exe), str(TOOLS.parent / "LaunchZh.lua")], cwd=str(env.ROOT))
        self.log_line("已启动，汉化版在独立窗口里运行。")

    def check_versions(self):
        """What upstream has published, next to the pinned and the installed versions."""

        def task():
            request = urllib.request.Request(LATEST_URL, headers={"User-Agent": "pob-zh-overlay"})
            with urllib.request.urlopen(request, timeout=30) as response:
                tag = json.load(response).get("tag_name", "")
            self.tasks.put(("latest", tag))

        self.run(task)

    def fetch_release(self):
        self.run_subprocess([sys.executable, "-I", str(TOOLS / "fetch_pob.py")])

    def extract_game_data(self):
        """Step 1 of the rebuild alone: the game's own data, out of its bundles into build/gamedata."""
        if not self.game.entry.get().strip():
            self.log_line("先选定游戏目录。")
            return
        self.run_subprocess([
            sys.executable, "-I", "-c",
            "import sys; sys.path.insert(0, 'tools'); import build_zh, env; "
            "print(build_zh.export_game_data(env.find_game(None), None))",
        ])

    def rebuild_all(self):
        """The whole rebuild, rebuild.cmd's work without the double-click dressing: with the
        folders this window has picked."""
        command = [sys.executable, "-I", str(TOOLS / "build_zh.py")]
        game = self.game.entry.get().strip()
        if game and env.holds_index(Path(game)):
            command += ["--game", game]
        font = self.font.entry.get().strip()
        if font and Path(font).is_file():
            command += ["--font", font]
        self.run_subprocess(command)

    def rebuild_atlases(self):
        """Step 4 of the rebuild alone: the atlases from the character set build/zh already holds."""
        font = self.font.entry.get().strip()
        if not (env.ZH / "Data").is_dir():
            self.log_line("build/zh 还没有生成：先跑一遍 rebuild.cmd，字库才有所要的字符集。")
            return
        if not font or not Path(font).is_file():
            self.log_line("先选一个字库文件。")
            return
        self.run_subprocess([
            sys.executable, "-I", "-c",
            "import sys; sys.path.insert(0, 'tools'); import build_zh; "
            "build_zh.build_atlases(sys.argv[1], 0)",
            font,
        ])

    def run_subprocess(self, command):
        """A command-line tool runs as it does by hand, its output line by line into the log."""

        def task():
            self.tasks.put(("log", ">>> " + " ".join(str(part) for part in command)))
            child = subprocess.Popen(
                command,
                cwd=str(TOOLS.parent),
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                encoding="utf-8",
                errors="replace",
                bufsize=1,
                env={**os.environ, "PYTHONUTF8": "1"},
            )
            for line in child.stdout:
                self.tasks.put(("log", line.rstrip("\n")))
            code = child.wait()
            self.tasks.put(("log", f"（退出码 {code}）"))
            self.tasks.put(("refresh", ""))

        self.run(task)

    def run(self, task):
        """One task at a time, on a thread; the buttons wait for it to come back."""
        if self.busy:
            return
        self.busy = True
        for button in self.buttons:
            button.configure(state="disabled")
        threading.Thread(target=self.guard(task), daemon=True).start()

    def guard(self, task):
        def run():
            try:
                task()
            except Exception as err:  # anything the task raises is a log line, not a crash
                self.tasks.put(("log", f"出错：{err}"))
            finally:
                self.tasks.put(("done", ""))

        return run

    # --- the plumbing between the threads and the widgets --------------------
    def log_line(self, text):
        self.log.configure(state="normal")
        self.log.insert("end", text + "\n")
        self.log.see("end")
        self.log.configure(state="disabled")

    def pump(self):
        """Everything the threads saw, on the window's own thread."""
        while True:
            try:
                kind, value = self.tasks.get_nowait()
            except queue.Empty:
                break
            if kind == "log":
                self.log_line(value)
            elif kind == "latest":
                self.latest.configure(text=value)
                if tag_newer(value, fetch_pob.RELEASE_TAG):
                    self.log_line(f"上游有新版 {value}：改 tools/fetch_pob.py 顶部的三个常量，再点获取发行版。")
                elif value == fetch_pob.RELEASE_TAG:
                    self.log_line("上游最新就是钉住的版本。")
                else:
                    self.log_line(f"上游最新 {value}，比钉住的 {fetch_pob.RELEASE_TAG} 还旧？")
            elif kind == "refresh":
                self.app.entry.configure(state="normal")
                self.app.entry.delete(0, "end")
                self.app.entry.insert(0, str(env.ROOT))
                self.app.entry.configure(state="readonly")
                self.local.configure(text=self.local_version_text())
            elif kind == "done":
                self.busy = False
                for button in self.buttons:
                    button.configure(state="normal")
                self.check_game()
                self.check_font()
        self.root.after(100, self.pump)


def main():
    window = tk.Tk()
    Window(window)
    window.mainloop()


if __name__ == "__main__":
    main()

/*
 * asmdbg.js -- a tiny x86-64 step debugger for blog posts.
 *
 * The program is real NASM output (see scripts/nasm_to_json.py); the CPU is
 * Unicorn.js (Unicorn engine compiled to WebAssembly, GPL-2.0), loaded from
 * a pinned CDN URL. Usage in a page:
 *
 *   <div class="asmdbg" data-program="lea_imul.json"
 *        data-inputs="rdi=6,rsi=4" data-watch="rdx:rax"></div>
 *   <script src="asmdbg.js"></script>
 *
 * data-inputs  registers the reader can set before running (name=default)
 * data-watch   extra rows; "hi:lo" shows a 128-bit signed register pair
 * data-regs    registers to display (default: all 16 GPRs)
 */
(function (root) {
  "use strict";

  const UNICORN_URL =
    "https://cdn.jsdelivr.net/npm/@alexaltea/unicorn-js@2.1.4/dist/unicorn_x86.js";

  const GPRS = ["rax", "rbx", "rcx", "rdx", "rsi", "rdi", "rbp", "rsp",
                "r8", "r9", "r10", "r11", "r12", "r13", "r14", "r15"];
  const FLAGS = [["CF", 0], ["PF", 2], ["AF", 4], ["ZF", 6],
                 ["SF", 7], ["DF", 10], ["OF", 11]];
  const STACK_BASE = 0x7ffe0000, STACK_SIZE = 0x10000;
  const PAGE = 0x1000;
  const MAX_STEPS = 100000;

  /* ------------------------------------------------------------------ */
  /* Engine: no DOM, so it can be tested under Node.                     */
  /* ------------------------------------------------------------------ */
  class AsmDbgEngine {
    constructor(uc, prog) {
      this.uc = uc;
      this.prog = prog;
      this.code = Uint8Array.from(prog.code.match(/../g).map((h) => parseInt(h, 16)));
      this.e = null;
    }

    reg(name) { return this.uc["X86_REG_" + name.toUpperCase()]; }

    /** Fresh CPU + memory; `init` maps register name -> BigInt. */
    reset(init = {}) {
      if (this.e) this.e.close();
      const uc = this.uc;
      const e = (this.e = new uc.Unicorn(uc.ARCH_X86, uc.MODE_64));
      const base = Math.floor(this.prog.org / PAGE) * PAGE;
      const end = this.prog.org + this.code.length;
      e.mem_map(base, Math.ceil((end - base) / PAGE) * PAGE, uc.PROT_ALL);
      e.mem_write(this.prog.org, this.code);
      e.mem_map(STACK_BASE, STACK_SIZE, uc.PROT_READ | uc.PROT_WRITE);
      e.reg_write_i64(this.reg("rsp"), BigInt(STACK_BASE + STACK_SIZE - 0x100));
      e.reg_write_i64(this.reg("rip"), BigInt(this.prog.org));
      for (const [k, v] of Object.entries(init)) e.reg_write_i64(this.reg(k), v);
      this.writes = [];
      e.hook_add(uc.HOOK_MEM_WRITE, (_e, _t, addr, size) => {
        this.writes.push({ addr: Number(addr), size });
      });
      this.steps = 0;
      this.done = false;
    }

    get rip() { return Number(this.e.reg_read_i64(this.reg("rip"))); }

    /** Execute exactly one instruction. Throws on emulation errors. */
    step() {
      if (this.done) return;
      this.writes = [];
      this.e.emu_start(this.rip, this.prog.stop, 0, 1);
      this.steps++;
      if (this.rip === this.prog.stop) this.done = true;
    }

    regs(names = GPRS) {
      const out = {};
      for (const n of names) out[n] = BigInt.asUintN(64, this.e.reg_read_i64(this.reg(n)));
      return out;
    }

    eflags() { return Number(BigInt.asUintN(64, this.e.reg_read_i64(this.reg("eflags")))); }

    mem(addr, size) { return this.e.mem_read(addr, size); }
  }

  /* ------------------------------------------------------------------ */
  /* Formatting helpers                                                  */
  /* ------------------------------------------------------------------ */
  const hex64 = (v) => "0x" + BigInt.asUintN(64, v).toString(16).padStart(16, "0");
  const s64 = (v) => BigInt.asIntN(64, v).toString();
  const esc = (s) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));

  function parseInt64(text) {
    let t = text.trim().replace(/_/g, "");
    const neg = t.startsWith("-");
    if (neg || t.startsWith("+")) t = t.slice(1);
    if (!/^(0x[0-9a-f]+|0b[01]+|\d+)$/i.test(t)) throw new Error("not an integer: " + text);
    const v = BigInt(t);
    return BigInt.asUintN(64, neg ? -v : v);
  }

  function qword(bytes, off) {
    let v = 0n;
    for (let i = 7; i >= 0; i--) v = (v << 8n) | BigInt(bytes[off + i]);
    return v;
  }

  /* ------------------------------------------------------------------ */
  /* UI                                                                  */
  /* ------------------------------------------------------------------ */
  class AsmDbgWidget {
    constructor(el, uc, prog) {
      this.el = el;
      this.prog = prog;
      this.engine = new AsmDbgEngine(uc, prog);
      this.regNames = (el.dataset.regs || GPRS.join(",")).split(",").map((s) => s.trim());
      this.inputs = (el.dataset.inputs || "").split(",").filter(Boolean).map((kv) => {
        const [name, def = "0"] = kv.split("=");
        return { name: name.trim(), def: def.trim() };
      });
      this.watch = (el.dataset.watch || "").split(",").filter(Boolean).map((s) => s.trim());
      this.byAddr = new Map(prog.insns.map((i) => [i.addr, i]));
      this.breakpoints = new Set();
      this.dataSyms = Object.entries(prog.symbols).filter(([, s]) => s.size > 0);
      this.render();
      this.reset();
    }

    initRegs() {
      const init = {};
      for (const inp of this.inputs) init[inp.name] = parseInt64(inp.box.value);
      return init;
    }

    /* -- actions ------------------------------------------------------- */
    reset() {
      try {
        this.engine.reset(this.initRegs());
      } catch (err) {
        return this.status(String(err.message || err), true);
      }
      this.initialMem = this.snapshotMem();
      this.prev = null;
      this.error = null;
      this.update();
    }

    step() {
      if (this.engine.done || this.error) return;
      this.prev = { regs: this.engine.regs(this.allRegNames()), flags: this.engine.eflags() };
      try {
        this.engine.step();
      } catch (err) {
        this.error = String(err.message || err);
      }
      this.update();
    }

    back() {
      const target = this.engine.steps - 1;
      if (target < 0) return;
      this.reset();
      for (let i = 0; i < target; i++) {
        if (i === target - 1) {
          this.prev = { regs: this.engine.regs(this.allRegNames()), flags: this.engine.eflags() };
        }
        this.engine.step();
      }
      this.update();
    }

    cont() {
      let n = 0;
      do {
        this.step();
      } while (!this.engine.done && !this.error && ++n < MAX_STEPS &&
               !this.breakpoints.has(this.engine.rip));
    }

    allRegNames() {
      const extra = this.watch.flatMap((w) => w.split(":"));
      return [...new Set([...this.regNames, ...extra, "rip"])];
    }

    snapshotMem() {
      return this.dataSyms.map(([, s]) => this.engine.mem(s.addr, s.size));
    }

    /* -- rendering ----------------------------------------------------- */
    render() {
      const p = this.prog;
      const inputs = this.inputs.map((i) =>
        `<label class="asmdbg-input">${esc(i.name)} = <input type="text" spellcheck="false"
            data-reg="${esc(i.name)}" value="${esc(i.def)}"></label>`).join("");

      const lines = p.source.map((text, idx) => {
        const ln = idx + 1;
        const ins = p.insns.find((i) => i.line === ln);
        const [code, ...rest] = text.split(";");
        const comment = rest.length ? `<span class="asmdbg-cmt">;${esc(rest.join(";"))}</span>` : "";
        return `<div class="asmdbg-line${ins ? " is-insn" : ""}" data-line="${ln}"
                  ${ins ? `data-addr="${ins.addr}" title="click to toggle a breakpoint"` : ""}>` +
          `<span class="asmdbg-bp"></span>` +
          `<span class="asmdbg-ln">${ln}</span>` +
          `<span class="asmdbg-addr">${ins ? ins.addr.toString(16) : ""}</span>` +
          `<span class="asmdbg-code">${esc(code)}${comment}</span></div>`;
      }).join("");

      const regRows = this.regNames.map((r) =>
        `<tr data-reg="${r}"><th>${r}</th><td class="hex"></td><td class="dec"></td></tr>`).join("");
      const watchRows = this.watch.map((w) =>
        `<tr data-watch="${esc(w)}"><th>${esc(w)}</th><td class="hex" colspan="2"></td></tr>`).join("");
      const flags = FLAGS.map(([f]) => `<span class="asmdbg-flag" data-flag="${f}">${f}</span>`).join("");
      const mem = this.dataSyms.map(([name, s], k) => {
        const rows = [];
        for (let off = 0; off + 8 <= s.size; off += 8) {
          rows.push(`<tr data-sym="${k}" data-off="${off}"><th>${esc(name)}[${off / 8}]</th>
            <td class="addr">${(s.addr + off).toString(16)}</td><td class="hex"></td><td class="dec"></td></tr>`);
        }
        return rows.join("");
      }).join("");

      this.el.innerHTML = `
        <div class="asmdbg-bar">
          ${inputs}
          <span class="asmdbg-buttons">
            <button data-act="reset" title="Reset (r)">⟲ Reset</button>
            <button data-act="back" title="Step back (p)">◀ Back</button>
            <button data-act="step" title="Step one instruction (n)">Step ▶</button>
            <button data-act="cont" title="Continue to breakpoint or end (c)">Continue ⏭</button>
          </span>
        </div>
        <div class="asmdbg-status" aria-live="polite"></div>
        <div class="asmdbg-main">
          <div class="asmdbg-src">${lines}</div>
          <div class="asmdbg-side">
            <table class="asmdbg-regs"><tbody>${regRows}<tr data-reg="rip"><th>rip</th><td class="hex"></td><td></td></tr>${watchRows}</tbody></table>
            <div class="asmdbg-flags">${flags}</div>
            ${mem ? `<table class="asmdbg-mem"><tbody>${mem}</tbody></table>` : ""}
          </div>
        </div>`;

      this.inputs.forEach((i) => (i.box = this.el.querySelector(`input[data-reg="${i.name}"]`)));
      this.el.tabIndex = 0;
      this.el.addEventListener("click", (ev) => {
        const btn = ev.target.closest("button[data-act]");
        if (btn) return this[btn.dataset.act]();
        const line = ev.target.closest(".asmdbg-line.is-insn");
        if (line) {
          const a = Number(line.dataset.addr);
          this.breakpoints.has(a) ? this.breakpoints.delete(a) : this.breakpoints.add(a);
          line.classList.toggle("has-bp");
        }
      });
      this.el.addEventListener("change", (ev) => { if (ev.target.matches("input")) this.reset(); });
      this.el.addEventListener("keydown", (ev) => {
        if (ev.target.matches("input") || ev.ctrlKey || ev.metaKey || ev.altKey) return;
        const act = { n: "step", p: "back", c: "cont", r: "reset" }[ev.key];
        if (act) { ev.preventDefault(); this[act](); }
      });
    }

    status(msg, isError = false) {
      const s = this.el.querySelector(".asmdbg-status");
      s.textContent = msg;
      s.classList.toggle("is-error", isError);
    }

    update() {
      const eng = this.engine;
      const regs = eng.regs(this.allRegNames());
      const rip = Number(regs.rip);
      const changed = (r) => this.prev && this.prev.regs[r] !== regs[r];

      this.el.querySelectorAll(".asmdbg-line").forEach((l) => {
        l.classList.toggle("is-current", Number(l.dataset.addr) === rip && !eng.done);
      });
      const cur = this.el.querySelector(".asmdbg-line.is-current");
      if (cur) {
        const src = this.el.querySelector(".asmdbg-src");
        const top = cur.offsetTop - src.offsetTop;
        if (top < src.scrollTop || top > src.scrollTop + src.clientHeight - cur.offsetHeight) {
          src.scrollTop = top - src.clientHeight / 3;
        }
      }

      for (const r of [...this.regNames, "rip"]) {
        const row = this.el.querySelector(`tr[data-reg="${r}"]`);
        row.querySelector(".hex").textContent = hex64(regs[r]);
        if (r !== "rip") row.querySelector(".dec").textContent = s64(regs[r]);
        row.classList.toggle("is-changed", r !== "rip" && changed(r));
      }
      for (const w of this.watch) {
        const [hi, lo] = w.split(":");
        const row = this.el.querySelector(`tr[data-watch="${w}"]`);
        const v = BigInt.asIntN(128, (regs[hi] << 64n) | regs[lo]);
        row.querySelector(".hex").textContent = v.toString() + "  (128-bit signed)";
        row.classList.toggle("is-changed", changed(hi) || changed(lo));
      }

      const fl = eng.eflags();
      for (const [f, bit] of FLAGS) {
        const node = this.el.querySelector(`[data-flag="${f}"]`);
        const on = (fl >> bit) & 1;
        node.classList.toggle("is-set", !!on);
        node.classList.toggle("is-changed", !!this.prev && ((this.prev.flags >> bit) & 1) !== on);
        node.title = `${f} = ${on}`;
      }

      const memNow = this.snapshotMem();
      this.el.querySelectorAll(".asmdbg-mem tr").forEach((row) => {
        const k = Number(row.dataset.sym), off = Number(row.dataset.off);
        const v = qword(memNow[k], off);
        const addr = this.dataSyms[k][1].addr + off;
        row.querySelector(".hex").textContent = hex64(v);
        row.querySelector(".dec").textContent = s64(v);
        row.classList.toggle("is-modified", v !== qword(this.initialMem[k], off));
        row.classList.toggle("is-changed", !!this.prev &&
          eng.writes.some((w) => w.addr < addr + 8 && addr < w.addr + w.size));
      });

      const ins = this.byAddr.get(rip);
      if (this.error) this.status(`Stopped: ${this.error}`, true);
      else if (eng.done) this.status(`Finished after ${eng.steps} instructions. ⟲ Reset or change the inputs to run again.`);
      else this.status(`Step ${eng.steps} · next: line ${ins ? ins.line : "?"} at ${rip.toString(16)}`);

      const at = (act) => this.el.querySelector(`button[data-act="${act}"]`);
      at("back").disabled = eng.steps === 0;
      at("step").disabled = at("cont").disabled = eng.done || !!this.error;
    }
  }

  /* ------------------------------------------------------------------ */
  /* Bootstrapping                                                       */
  /* ------------------------------------------------------------------ */
  let ucPromise = null;
  function loadUnicorn() {
    if (!ucPromise) {
      ucPromise = new Promise((resolve, reject) => {
        const s = document.createElement("script");
        s.src = UNICORN_URL;
        s.crossOrigin = "anonymous";
        s.onload = () => root.MUnicorn().then(resolve, reject);
        s.onerror = () => reject(new Error("could not load Unicorn.js from " + UNICORN_URL));
        document.head.appendChild(s);
      });
    }
    return ucPromise;
  }

  async function mount(el) {
    el.classList.add("asmdbg-loading");
    el.textContent = "Loading the x86-64 emulator…";
    try {
      const [uc, prog] = await Promise.all([
        loadUnicorn(),
        fetch(el.dataset.program).then((r) => {
          if (!r.ok) throw new Error(`could not load ${el.dataset.program} (${r.status})`);
          return r.json();
        }),
      ]);
      el.classList.remove("asmdbg-loading");
      new AsmDbgWidget(el, uc, prog);
    } catch (err) {
      el.textContent = "The debugger failed to start: " + (err.message || err);
      el.classList.add("asmdbg-failed");
    }
  }

  if (typeof module !== "undefined" && module.exports) {
    module.exports = { AsmDbgEngine, parseInt64 };
  }
  if (typeof document !== "undefined") {
    const start = () => document.querySelectorAll(".asmdbg[data-program]").forEach(mount);
    document.readyState === "loading" ? document.addEventListener("DOMContentLoaded", start) : start();
  }
})(typeof globalThis !== "undefined" ? globalThis : this);

#!/usr/bin/env python3
"""Differential testing of features in combination. See docs/REGRESSION-STRATEGY.md.

Every silent miscompilation found late in BloodC sat where two or more features met: a signed case label and a
128-bit switch, a packed member reached through a subscript, a bit-field at the end of a static object. Each seed
here builds one program that mixes all of these:

  - integer members and bit-fields of every width and signedness, converted into one another;
  - packed, `#pragma pack` and naturally aligned layouts, nested in arrays of structures;
  - bit-fields next to ordinary members, and what assignment, `++`, comma and `?:` yield from them;
  - static initializers (positional, designated, overriding) and objects placed in their own section;
  - anonymous structures and unions, with their own packing;
  - work the optimizer transforms: loops over member arrays, switches, comparisons across signedness, aggregate
    copies, and calls through volatile pointers so nothing is folded away.

A seed counts when GCC and Clang agree at -O0 and -O2 and UBSan finds no undefined behaviour. BloodC must then
print the same at -O0 and -O2. Separately, every load and store in BloodC's IR that claims an alignment above 1 is
checked at run time (as is every `byval` argument): a claim the address does not meet fails even where the processor would not fault.

usage: tests/interactions.py [--bloodc PATH] [--start N] [--count N] [--emit SEED]
"""
import argparse, concurrent.futures as cf, os, pathlib, random, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
# name, width in bits, signed
TYPES = [("signed char", 8, True), ("unsigned char", 8, False), ("short", 16, True), ("unsigned short", 16, False),
         ("int", 32, True), ("unsigned", 32, False), ("long", 64, True), ("unsigned long", 64, False),
         ("__int128", 128, True), ("unsigned __int128", 128, False), ("_Bool", 1, False)]
BIT_TYPES = [t for t in TYPES if t[1] <= 64]     # BloodC refuses 128-bit bit-fields with a diagnostic
INT, UINT = ("int", 32, True), ("unsigned", 32, False)
# Values at the edges of every width. Each has a literal that is valid without a cast.
EDGES = [0, 1, 2, 5, -1, -2, -5, 127, 128, -128, -129, 255, 256, 32767, 32768, -32768, 65535, 65536,
         2**31 - 1, 2**31, -2**31, 2**32 - 1, 2**32, 2**63 - 1, -2**63, 2**63, 2**64 - 1]


def lit(v):
    if v == -2**63:
        return "(-9223372036854775807L - 1)"
    if v >= 2**63:
        return f"{v}UL"
    if v >= 2**31 or v < -2**31:
        return f"({v}L)"
    return f"({v})" if v < 0 else str(v)


class Leaf:
    def __init__(self, name, t, bits=None, volatile=False):
        self.name, self.t, self.bits, self.volatile = name, t, bits, volatile

    def decl(self):
        return ("volatile " if self.volatile else "") + f"{self.t[0]} {self.name}" + (f" : {self.bits}" if self.bits is not None else "") + ";"


class Array:
    def __init__(self, name, t, n):
        self.name, self.t, self.n = name, t, n

    def decl(self):
        return f"{self.t[0]} {self.name}[{self.n}];"


class Pad:
    """An unnamed bit-field: no name, no initializer."""
    def __init__(self, t, bits):
        self.t, self.bits, self.name = t, bits, None

    def decl(self):
        return f"{self.t[0]} : {self.bits};"


class Nested:
    """A member of an earlier structure type, or an array of them."""
    def __init__(self, name, record, n):
        self.name, self.record, self.n = name, record, n

    def decl(self):
        return f"struct {self.record.tag} {self.name}" + (f"[{self.n}]" if self.n else "") + ";"


class Record:
    """A structure or union. With a tag it is a named type, without one an anonymous member."""
    def __init__(self, members, union=False, packed=False, tag=None, pragma=0):
        self.members, self.union, self.packed, self.tag, self.pragma, self.name = members, union, packed, tag, pragma, None

    def decl(self):
        key = "union" if self.union else "struct"
        attr = " __attribute__((packed))" if self.packed else ""
        tag = f" {self.tag}" if self.tag else ""
        text = f"{key}{attr}{tag} {{ " + " ".join(m.decl() for m in self.members) + " };"
        if self.pragma:
            text = f"\n#pragma pack(push, {self.pragma})\n{text}\n#pragma pack(pop)\n"
        return text


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.n = 0
        self.getters = {}          # (path, tag) -> name of a function returning that member by value

    def name(self):
        self.n += 1
        return f"m{self.n}"

    # ---- types

    def scalar(self, union=False, overlaid=False):
        r = self.r
        w = r.random()
        # Storage shared through a union can hold any bytes, which are not all values of _Bool.
        allowed = lambda ts: [t for t in ts if not (overlaid and t[0] == "_Bool")]
        if w < 0.45:
            t = r.choice(allowed(BIT_TYPES))
            bits = 1 if t[1] == 1 else r.choice([1, t[1], r.randint(1, t[1]), r.randint(1, min(t[1], 12))])
            if not union and r.random() < 0.08:
                return Pad(t, r.choice([0, bits]) if t[1] > 1 else 0)
            return Leaf(self.name(), t, bits, r.random() < 0.06)
        t = r.choice(allowed(TYPES))
        if w < 0.65:
            return Array(self.name(), t, r.choice([2, 3, 5, 9, 17, 33]))
        return Leaf(self.name(), t, volatile=r.random() < 0.06)

    def record(self, depth, union=False, tag=None, nested=(), overlaid=False):
        r = self.r
        members = []
        for _ in range(r.randint(2, 3) if union else r.randint(2, 7 if tag else 4)):
            w = r.random()
            if depth < 2 and w < 0.22:
                members.append(self.record(depth + 1, union=r.random() < 0.35, overlaid=overlaid or union))
            elif nested and not union and w < 0.34:
                members.append(Nested(self.name(), r.choice(nested), r.choice([0, 0, 2, 3])))
            else:
                members.append(self.scalar(union, overlaid or union))
        # A union is initialized through its first member, which therefore has a name.
        if union and isinstance(members[0], Pad):
            members[0] = Leaf(self.name(), INT)
        if not any(isinstance(m, (Leaf, Array)) for m in members):
            members.append(Leaf(self.name(), r.choice(TYPES[:-1])))
        # A bit-field at the very end is where a static object's size and sizeof part ways.
        if not union and r.random() < 0.3:
            members.append(Leaf(self.name(), INT, r.randint(1, 30)))
        pragma = r.choice([1, 2, 4]) if tag and r.random() < 0.2 else 0
        return Record(members, union, not pragma and r.random() < (0.45 if tag else 0.35), tag, pragma)

    # ---- the paths that can be named, relative to an object of a record

    def paths(self, rec):
        leaves, arrays, aggregates = [], [], []
        for m in rec.members:
            if isinstance(m, Leaf):
                leaves.append(("." + m.name, m.t, m.bits))
            elif isinstance(m, Array):
                arrays.append(("." + m.name, m.t, m.n))
                leaves += [(f".{m.name}[{k}]", m.t, None) for k in range(m.n)]
            elif isinstance(m, Record):
                l, a, g = self.paths(m)
                leaves, arrays, aggregates = leaves + l, arrays + a, aggregates + g
            elif isinstance(m, Nested):
                l, a, g = self.paths(m.record)
                for p in [f".{m.name}[{k}]" for k in range(m.n)] if m.n else ["." + m.name]:
                    aggregates.append((p, m.record.tag))
                    leaves += [(p + s, t, b) for s, t, b in l]
                    arrays += [(p + s, t, n) for s, t, n in a]
                    aggregates += [(p + s, tag) for s, tag in g]
        return leaves, arrays, aggregates

    # ---- constant expressions and initializers

    def constant(self, t):
        r = self.r
        v = r.choice(EDGES + [r.randint(-1000, 1000), r.getrandbits(48)])
        if t[1] > 64 or r.random() < 0.55:
            return lit(v)
        u = r.choice([x for x in TYPES if x[1] <= 64])
        w = r.choice(EDGES)
        return r.choice([f"({u[0]}){lit(v)}", f"(long)({u[0]}){lit(v)}", f"{lit(v)} {r.choice(['^', '&', '|'])} {lit(w)}",
                         f"({lit(v)} < {lit(w)})", f"(long)sizeof(struct E) * {r.randint(-3, 3)}",
                         f"(unsigned){lit(v)} / {r.randint(1, 9)}u", f"(long){lit(v)} >> {r.randint(0, 31)}"])

    def value(self, m):
        if isinstance(m, Leaf):
            return self.constant(m.t)
        if isinstance(m, Array):
            return "{" + ", ".join(self.constant(m.t) for _ in range(m.n)) + "}"
        if isinstance(m, Nested):
            if m.n:
                return "{" + ", ".join(self.init(m.record) for _ in range(m.n)) + "}"
            return self.init(m.record)
        return self.init(m)

    def init(self, rec):
        if self.r.random() < 0.4:
            return "{" + ", ".join(self.designated(rec)) + "}"
        members = rec.members[:1] if rec.union else rec.members
        return "{" + ", ".join(self.value(m) for m in members if not isinstance(m, Pad)) + "}"

    def designated(self, rec):
        """`.name = value` items; members of anonymous aggregates are named directly."""
        items = []
        for m in rec.members[:1] if rec.union else rec.members:
            if isinstance(m, Record):
                items += self.designated(m)
            elif not isinstance(m, Pad):
                items.append(f".{m.name} = {self.value(m)}")
        if not rec.union:
            self.r.shuffle(items)
            own = [m for m in rec.members if isinstance(m, Leaf)]
            if own and self.r.random() < 0.3:      # the later designator wins
                m = self.r.choice(own)
                items.append(f".{m.name} = {self.value(m)}")
        return items

    # ---- operations

    def labels(self, t):
        """Case labels for a controlling expression of promoted type t, written as values of either signedness."""
        width, signed = t[1], t[2]

        def convert(v):
            v &= (1 << width) - 1
            return v - (1 << width) if signed and v >= 1 << (width - 1) else v

        used, out = [], []
        for _ in range(self.r.randint(2, 7)):
            v = self.r.choice(EDGES)
            hi = v + self.r.choice([0, 0, 0, 1, 3, 6])
            a, b = convert(v), convert(hi)
            if a > b or b - a != hi - v or any(a <= y and x <= b for x, y in used) or hi not in range(-2**63, 2**64):
                continue
            used.append((a, b))
            out.append(f"case {lit(v)}:" if v == hi else f"case {lit(v)} ... {lit(hi)}:")
        return out

    def statement(self, leaves, arrays, aggregates):
        r = self.r
        elem = lambda: f"p->a[{r.choice(['i', 'j', 'i', '(i + 1) & 3', str(r.randint(0, 3))])}]"
        leaf = lambda: r.choice(leaves)
        path, t, bits = leaf()
        L, R = elem() + path, elem() + leaf()[0]
        kind = r.choice(["assign", "compound", "compound", "incdec", "switch", "switch", "compare", "select",
                         "copy", "loop", "loop", "across", "value", "value", "divide"])
        if kind == "assign":
            return f"{L} = {r.choice([R, R, self.constant(t)])};"
        if kind == "compound":
            op = r.choice(["+", "-", "*", "&", "|", "^", ">>", "<<", "/", "%"])
            if op == ">>" or (op == "<<" and not t[2] and t[1] > 1):
                return f"{L} {op}= (int)({R} & 7);"
            if op in ("/", "%"):
                return f"{L} {op}= (int)({R} & 7) + 1;"
            return f"{L} {'^' if op == '<<' else op}= {R};"
        if kind == "incdec":
            if t[0] == "_Bool":
                return f"{L} ^= 1;"
            e = r.choice([f"{L}++", f"++{L}", f"{L}--", f"--{L}"])
            return f"acc = acc * 131 + (unsigned long)({e});"
        if kind == "value":
            # What an assignment, `++`, a comma or `?:` yields from a bit-field still promotes by its width.
            forms = [f"({L} = {R})", f"({L} = {self.constant(t)})", f"(side++, {L})", f"({L} ?: 1)", f"({L} ^= {R})"]
            if t[0] != "_Bool":
                forms += [f"(++{L})", f"(--{L})"]
            e = r.choice(forms)
            use = r.choice([f"({e} - {r.randint(1, 9)} < 0)", f"(-{e} < 0)", f"(unsigned long)(-7 / ({e} | 1))",
                            f"(unsigned long)(~{e} >> 1)", f"(long)({e} - 100)"])
            return f"acc = acc * 131 + {use};"
        if kind == "divide":
            x, op = r.choice(["int", "long", "unsigned"]), r.choice(["/", "%"])
            return f"if ({R}) {{ {x} x = -1000003; x {op}= (side++, {R}); acc = acc * 131 + (unsigned long)x; }}"
        if kind == "switch":
            control, pt = L, t
            if bits is not None and bits > 32:
                control = f"({t[0]}){L}"             # GCC and Clang promote wide bit-fields differently
            elif bits is not None and bits == 32 and not t[2]:
                pt = UINT
            elif bits is not None or t[1] < 32:
                pt = INT
            body = " ".join(f"{c} acc = acc * 131 + {k + 1}; break;" for k, c in enumerate(self.labels(pt)))
            return f"switch ({control}) {{ {body} default: acc = acc * 131; }}"
        if kind == "compare":
            c = lit(r.choice(EDGES))
            return (f"acc = acc * 131 + ({L} < {R}) + 2 * ({L} == {c}) + 4 * ({L} > -1) + 8 * (-1 < {R})"
                    f" + 16 * ({L} >= 0x80000000u);")
        if kind == "select":
            return f"{L} = {R} < {elem() + leaf()[0]} ? {elem() + leaf()[0]} : {elem() + leaf()[0]};"
        if kind == "copy" and aggregates:
            s, tag = r.choice(aggregates)
            same = r.choice([x for x, g in aggregates if g == tag])
            d, x, y = elem() + s, elem() + same, elem() + same
            get = self.getters.setdefault((same, tag), f"get{len(self.getters)}")
            # By value in registers or on the stack, behind other arguments, as a variadic argument, and returned
            # straight from where the member lies.
            return r.choice([f"{d} = {x};", f"{d} = v_{tag}({x});", f"{d} = v_{tag}({L} < {R} ? {x} : {y});",
                             f"{d} = many_{tag}(1, 2, 3, 4, 5, 6, {x});", f"{d} = var_{tag}(2, {x}, {y});",
                             f"{d} = {get}(p, {r.randint(0, 3)});",
                             "p->a[i] = p->a[j];", "p->a[i] = v_E(p->a[j]);", "p->a[i] = var_E(2, p->a[j], p->a[i]);",
                             "p->a[i] = many_E(1, 2, 3, 4, 5, 6, p->a[j]);"])
        if kind == "loop" and arrays:
            a, at, n = r.choice(arrays)
            b, _, m = r.choice(arrays)
            d, s, op = elem() + a, elem() + b, r.choice(["+", "^", "-", "|"])
            return f"for (int k = 0; k < {n}; k++) {d}[k] {op}= {s}[k % {m}] + k;"
        if kind == "across":
            op = r.choice(["+", "^", "-"])
            return f"for (int k = 0; k < 4; k++) p->a[k]{path} {op}= p->a[(k + 1) & 3]{leaf()[0]};"
        return r.choice(["p->a[i] = v_E(p->a[j]);", f"{L} = {R};"])


def gen(seed):
    g = Gen(seed)
    r = g.r
    inner = g.record(1, tag="I")
    elem = g.record(0, tag="E", nested=[inner])
    outer_packed = " __attribute__((packed))" if r.random() < 0.4 else ""
    leaves, arrays, aggregates = g.paths(elem)
    out = ["#include <stdarg.h>", "#include <stddef.h>", "#include <stdio.h>", "typedef unsigned __int128 u128;",
           "static void pv(u128 v) { printf(\" %lx:%lx\", (unsigned long)(v >> 64), (unsigned long)v); }",
           "static void dump(const void *p, size_t n) { const unsigned char *c = p; "
           "for (size_t i = 0; i < n; i++) printf(\"%02x\", c[i]); puts(\"\"); }",
           inner.decl(), elem.decl(), f"struct{outer_packed} T {{ char lead; struct E a[4]; }};",
           "static unsigned long acc, side;"]
    for t in ("I", "E"):
        out.append(f"static struct {t} v_{t}(struct {t} x) {{ return x; }}")
        out.append(f"static struct {t} many_{t}(long a, long b, long c, long d, long e, long f, struct {t} x) "
                   "{ acc = acc * 131 + a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f; return x; }")
        out.append(f"static struct {t} var_{t}(int n, ...) {{ va_list ap; va_start(ap, n); struct {t} x = va_arg(ap, struct {t}); "
                   f"if (acc & 1) x = va_arg(ap, struct {t}); va_end(ap); return x; }}")
    init = "{1, {" + ", ".join(g.init(elem) for _ in range(4)) + "}}"
    out.append(f"static struct T g = {init};")
    # Objects alone in their sections: what the section spans must be sizeof.
    for k, rec in enumerate((inner, elem)):
        out.append(f"static struct {rec.tag} s{k} __attribute__((section(\"tab{k}\"), used)) = {g.init(rec)};")
        out.append(f"extern char __start_tab{k}[], __stop_tab{k}[];")
    show = " ".join(f"pv((u128)p->a[k]{s});" for s, _, _ in leaves)
    out.append(f"static void show(const struct T *p) {{ for (int k = 0; k < 4; k++) {{ {show} puts(\"\"); }} }}")
    ops = r.randint(6, 10)
    bodies = ["\n    ".join(g.statement(leaves, arrays, aggregates) for _ in range(r.randint(3, 8))) for _ in range(ops)]
    out += [f"static struct {tag} {name}(struct T *p, int i) {{ return p->a[i]{path}; }}"
            for (path, tag), name in g.getters.items()]
    out += [f"static void f{k}(struct T *p, int i, int j) {{\n    {body}\n}}" for k, body in enumerate(bodies)]
    out.append(f"static void (*volatile fs[])(struct T *, int, int) = {{{', '.join(f'f{k}' for k in range(ops))}}};")
    main = ["printf(\"size %zu %zu %zu\\n\", sizeof(struct I), sizeof(struct E), sizeof(struct T));",
            "printf(\"align %zu %zu %zu\\n\", _Alignof(struct I), _Alignof(struct E), _Alignof(struct T));",
            "printf(\"section %td %td\\n\", __stop_tab0 - __start_tab0, __stop_tab1 - __start_tab1);",
            "dump(__start_tab0, sizeof s0); dump(__start_tab1, sizeof s1);",
            f"struct T local = {init};",
            "puts(\"static\"); show(&g); puts(\"automatic\"); show(&local);"]
    for k in range(ops):
        i, j = r.randint(0, 3), r.randint(0, 3)
        obj = r.choice(["g", "g", "local"])
        main.append(f"fs[{k}](&{obj}, {i}, {j}); printf(\"f{k} %lx\\n\", acc); show(&{obj});")
    out.append("int main(void) {\n  " + "\n  ".join(main) + "\n  return 0;\n}")
    return "\n".join(out) + "\n"


# ---- running

ACCESS = re.compile(r'^\s*(?:%[\w.]+ = )?(?:load|store)\b.*?\bptr (%[\w.]+|@"[^"]*"|@[\w.$]+)'
                    r'(?: (?:syncscope\("\w+"\) )?(?:unordered|monotonic|acquire|release|acq_rel|seq_cst))?, align (\d+)')
ATOMIC_OP = re.compile(r'^\s*(?:%[\w.]+ = )?(?:atomicrmw \w+|cmpxchg)\s+(?:volatile\s+)?ptr (%[\w.]+|@"[^"]*"|@[\w.$]+),.*?, align (\d+)')


# A `byval` argument claims an alignment for the address it is copied from.
BYVAL = re.compile(r'byval\(\[\d+ x i8\]\) align (\d+) (%[\w.]+|@"[^"]*"|@[\w.$]+)')


def claims(line):
    m = ACCESS.match(line) or ATOMIC_OP.match(line)
    if m:
        return [(m[1], int(m[2]))]
    if re.match(r"\s*(%[\w.]+ = )?(tail )?call ", line):
        return [(p, int(a)) for a, p in BYVAL.findall(line)]
    return []


def instrument(ir):
    """Adds a run-time check before every access that claims an alignment above 1."""
    out, checks = [], 0
    for line in ir.splitlines():
        for pointer, align in claims(line):
            if align > 1:
                out.append(f"  %alignptr{checks} = ptrtoint ptr {pointer} to i64")
                out.append(f"  %alignrem{checks} = and i64 %alignptr{checks}, {align - 1}")
                out.append(f"  call void @interactions_aligned(i64 %alignrem{checks}, i64 {align})")
                checks += 1
        out.append(line)
    out.append("declare void @interactions_aligned(i64, i64)")
    return "\n".join(out) + "\n", checks


CHECKER = ("#include <stdio.h>\n#include <stdlib.h>\nvoid interactions_aligned(long rem, long claim) {\n"
           "  if (rem) { printf(\"MISALIGNED: claims align %ld, address is %ld past it\\n\", claim, rem); fflush(stdout); abort(); }\n}\n")


def run(cmd, timeout=120):
    try:
        q = subprocess.run(cmd, capture_output=True, text=True, errors="replace", timeout=timeout)
    except subprocess.TimeoutExpired:
        return None, "timed out"
    return q.returncode, q.stdout + q.stderr


def build_and_run(cmd, exe):
    code, text = run([*cmd, "-o", exe])
    if code != 0:
        return "compile", text[:600]
    code, text = run([exe], timeout=30)
    os.unlink(exe)
    return code, text


def one(seed, cc, d):
    src = f"{d}/{seed}.c"
    pathlib.Path(src).write_text(gen(seed))
    refs = {}
    for name, opts in (("clang -O0", ["clang", "-O0"]), ("clang -O2", ["clang", "-O2"]), ("gcc -O0", ["gcc", "-O0"]),
                       ("gcc -O2", ["gcc", "-O2"]),
                       # Trap mode needs no sanitizer run-time library, which the CI image does not have.
                       ("ubsan", ["clang", "-O0", "-fsanitize=undefined", "-fno-sanitize=alignment",
                                  "-fsanitize-trap=undefined"])):
        refs[name] = build_and_run([*opts, "-w", "-fwrapv", src], f"{d}/{seed}.ref")
    want = refs["clang -O0"]
    if want[0] != 0 or refs["ubsan"] != want:
        bad = want if want[0] != 0 else refs["ubsan"]
        return seed, "rejected", f"the reference failed or has undefined behaviour ({bad[0]}): {bad[1][-600:]}"
    # Where the references disagree there is no expected output, but BloodC's alignment claims must still hold.
    differ = any(v != want for v in refs.values())
    got = {} if differ else {o: build_and_run([cc, o, src], f"{d}/{seed}{o}") for o in ("-O0", "-O2")}
    # The alignment claims, in BloodC's own IR.
    ll, checked, checker = f"{d}/{seed}.ll", f"{d}/{seed}.checked.ll", f"{d}/checker.c"
    code, text = run([cc, "-S", src, "-o", ll])
    if code != 0:
        got["alignment"] = ("compile", text[:600])
    else:
        ir, checks = instrument(pathlib.Path(ll).read_text())
        if not checks:
            return seed, "rejected", "no alignment claim was found in the IR: the pattern no longer matches it"
        pathlib.Path(checked).write_text(ir)
        got["alignment"] = build_and_run(["clang", "-w", "-O0", checked, checker], f"{d}/{seed}.align")
    if differ:
        code, text = got["alignment"]
        if code == 0:
            return seed, "skipped", ""
        return seed, "failed", f"alignment (references differ): exit {code}: {text[-300:]}"
    for name, (code, text) in got.items():
        if (code, text) != want:
            a, b = want[1].splitlines(), text.splitlines()
            k = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
            return seed, "failed", (f"{name}: exit {code}, line {k + 1}:\n  want {a[k][:160] if k < len(a) else ''}"
                                    f"\n  got  {b[k][:300] if k < len(b) else ''}")
    return seed, "accepted", ""


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--bloodc", default=str(ROOT / "build/bloodc"))
    p.add_argument("--start", type=int, default=1)
    p.add_argument("--count", type=int, default=200)
    p.add_argument("--emit", type=int)
    a = p.parse_args()
    if a.emit is not None:
        print(gen(a.emit))
        return 0
    if a.count <= 0:
        print("interactions: accepted=0 rejected=0 skipped=0 failed=0 (count must be positive)")
        return 1
    tally = {"accepted": 0, "rejected": 0, "skipped": 0, "failed": 0}
    with tempfile.TemporaryDirectory() as d, cf.ThreadPoolExecutor(len(os.sched_getaffinity(0))) as ex:
        pathlib.Path(f"{d}/checker.c").write_text(CHECKER)
        cc = os.path.abspath(a.bloodc)
        for seed, kind, why in ex.map(lambda s: one(s, cc, d), range(a.start, a.start + a.count)):
            tally[kind] = tally.get(kind, 0) + 1
            if kind in ("failed", "rejected"):
                print(f"{kind.upper()} seed {seed}: {why}", flush=True)
    print(f"interactions: accepted={tally['accepted']} rejected={tally['rejected']} "
          f"skipped={tally['skipped']} failed={tally['failed']}")
    # Cannot pass with zero accepted seeds, any rejected/failed seed, or too many skipped seeds.
    enough = tally["accepted"] > 0 and tally["accepted"] >= a.count * 9 // 10
    return 1 if tally["failed"] or tally["rejected"] or not enough else 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Nesting limits: each construct compiles up to its documented depth, stops with a diagnostic one level past it,
and never crashes or hangs, at -O0 and -O2.

usage: tests/nesting_limits.py path/to/bloodc

A compile that exits 0 is accepted; exit 1 is a diagnostic. Any other exit (a signal, a timeout) fails the test.
The limits and their reasons are in docs/LIMITS.md. A limit that changes must change there too.
"""
import os
import subprocess
import sys
import tempfile

BIN = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else "build/bloodc"
OPTS = ["-O0", "-O2"]
passed = failed = 0


def ok(name):
    global passed
    passed += 1
    print(f"PASS {name}")


def bad(name, why):
    global failed
    failed += 1
    print(f"FAIL {name}: {why}")


def fn(body):
    return "void g(void) {\n" + body + "\n}\n"


def parens(n):
    return fn(f"int x = {'(' * n}1{')' * n}; (void)x;")


def ternary_else(n):
    return fn("int x = " + "1?1:" * n + "1; (void)x;")


def ternary_mid(n):
    return fn("int x = " + "1?" * n + "1" + ":1" * n + "; (void)x;")


def unary(n):
    return fn("int x = " + "!" * n + "1; (void)x;")


def cast(n):
    return fn("int x = " + "(int)" * n + "1; (void)x;")


def sizeof(n):
    return fn("unsigned long x = " + "sizeof(" * n + "1" + ")" * n + "; (void)x;")


def call_chain(n):
    return "int f(int a);\n" + fn("int x = " + "f(" * n + "1" + ")" * n + "; (void)x;")


def postfix(n):
    return ("struct s { struct s *p; };\n"
            + fn(f"struct s v; struct s *q = &v; struct s *r = q{'->p' * n}; int x = r != 0; (void)x;"))


def arr_dims(n):
    return fn(f"int a{'[1]' * n}; (void)a;")


def decl_paren(n):
    return fn(f"int {'(' * n}x{')' * n}; (void)x;")


def struct_nest(n):
    body = "".join(" { int m; struct b" for _ in range(n - 1)) + " { int m; }" + "".join(" m2; }" for _ in range(n - 1))
    return fn(f"struct a{body} v; (void)v;")


def init_brace(n):
    return fn(f"int a{'[1]' * n} = {'{' * n}1{'}' * n}; (void)a;")


def block(n):
    return "void g(void) " + "{" * n + "}" * n + "\n"


def if_nest(n):
    return fn("if (1) " * n + "return;")


def binary_left(n):
    return fn("int x = " + "+".join(["1"] * (n + 1)) + "; (void)x;")


def binary_var(n):
    # Non-constant operands: the tree keeps one level per operator, so this is the chain that must be bounded.
    return fn("int a = 1; int x = a" + "+a" * n + "; (void)x;")


def binary_mixed(n):
    # Mixed types: each operator wraps its left operand in an implicit conversion, so one operator builds two nodes.
    return fn("int a = 1; long b = 1; int x = (a<b)" + "==b" * n + "; (void)x;")


def subscript_chain(n):
    # Subscripts on a pointer: each one builds an addition and a dereference.
    return fn("int " + "*" * 800 + "p = 0; int x = p" + "[0]" * n + "; (void)x;")


def float_chain(n):
    # Floating-point constants are not folded, so each operator builds a node.
    return fn("double x = 1.0" + "+1.0" * n + "; (void)x;")


def statements_and_chain(n):
    # 100 nested braced if statements, then an assignment whose operator chain has n operators: one budget covers both.
    return fn("int a = 1; int x = 0;\n" + "if (a) { " * 100 + "x = a" + "+a" * n + "; " + "} " * 100 + "(void)x;")


def stacked_chains(n):
    # A chain whose first operand is itself a chain: the operators stack, so both spend from one budget.
    h = n // 2
    return fn("int a = 1; int x = (a" + "+a" * h + ")" + "+a" * (n - h) + "; (void)x;")


def typeof_nest(n):
    # typeof nests a type name inside a type name; the type name is charged against the budget.
    return fn("__typeof__(" * n + "int" + ")" * n + " x = 0; (void)x;")


def atomic_nest(n):
    return fn("_Atomic(" * n + "int" + ")" * n + " x = 0; (void)x;")


def assign_chain(n):
    # Plain assignments nest to the right: a = a = ... 1. Each level is an assignment level and costs one unit.
    return fn("int a = 1; " + "a = " * n + "1; (void)a;")


def compound_chain(n):
    # Compound assignments nest to the right: a += a += ... The lowering walks the chain, so each level costs four units.
    return fn("int a = 1; a " + "+= a " * n + ";")


def comma_var(n):
    return fn("int a = 1; int x = (a" + ",a" * n + "); (void)x;")


def macro_args(n):
    # Macro calls nested in macro arguments expand inside each other.
    return "#define f(x) x\nint v = " + "f(" * n + "1" + ")" * n + ";\n"


def pp_if_paren(n):
    return "#if " + "(" * n + "1" + ")" * n + "\nint x;\n#endif\n"


def pp_unary(n):
    return "#if " + "!" * n + "1\nint x;\n#endif\n"


def pp_if_chain(n):
    return "#if " + "+".join(["1"] * (n + 1)) + "\nint x;\n#endif\n"


def pp_nested_if(n):
    return "".join("#if 1\n" for _ in range(n)) + "int x;\n" + "#endif\n" * n


def case_labels(n):
    body = "".join(f"case {i}:\n" for i in range(n))
    return "int f(int x) { switch (x) {\n" + body + "return 1;\n} return 0; }\n"


def sibling_groups(n):
    # Ten parenthesised chains side by side. Lowering finishes one before it starts the next, so they do not stack.
    group = "(a" + "+a" * n + ")"
    return fn("int a = 1; int x = " + " + ".join([group] * 10) + "; (void)x;")


def sibling_args(n):
    # Arguments are siblings: many of them, each a chain, cost what the deepest one costs.
    return ("int f(int a, ...);\n" + fn("int a = 1; int x = f(" + ", ".join(["a" + "+a" * 20] * n) + "); (void)x;"))


# (name, generator, depth that must compile, depth that must be refused; None = no refusal expected at this depth)
CASES = [
    ("parentheses", parens, 259, 260),          # C11 minimum: 63 (measured: 259 accepted, 260 refused)
    ("ternary chain, else branch", ternary_else, 777, 778),
    ("ternary chain, middle branch", ternary_mid, 777, 778),
    ("unary operators", unary, 388, 389),
    ("casts", cast, 776, 777),
    ("sizeof", sizeof, 194, 195),
    ("call arguments", call_chain, 259, 260),
    ("postfix chain", postfix, 194, 195),
    ("array declarator dimensions", arr_dims, 776, 777),  # C11 minimum: 12 declarator levels
    ("parenthesized declarator", decl_paren, 778, 779),
    ("struct nesting", struct_nest, 778, 779),          # C11 minimum: 15 levels
    ("initializer braces", init_brace, 776, 777),
    ("blocks", block, 781, 782),                        # C11 minimum: 63 levels
    ("if statements", if_nest, 777, 778),
    ("#if parentheses", pp_if_paren, 389, 390),          # C11 minimum: 63 levels of conditional inclusion
    ("#if unary operators", pp_unary, 778, 779),
    ("binary operator chain (non-constant)", binary_var, 389, 390),
    ("comma chain (non-constant)", comma_var, 388, 389),
    ("macro argument nesting", macro_args, 781, 782),
    ("binary operators, mixed types", binary_mixed, 193, 194),
    ("subscript chain", subscript_chain, 97, 98),
    ("floating-point operator chain", float_chain, 389, 390),
    ("compound assignment chain", compound_chain, 155, 156),
    ("typeof nesting", typeof_nest, 778, 779),
    ("assignment chain", assign_chain, 776, 777),
    ("_Atomic type nesting", atomic_nest, 778, 779),
    ("statements and operators share one budget", statements_and_chain, 288, 289),
    ("stacked operator chains share one budget", stacked_chains, 388, 389),
]
# Siblings inside one expression stand beside each other, so their number is not nesting.
def stmt_expr(statement):
    def gen(n):
        return ("int a, b, s; void h(int);\nvoid g(void) { int r = ({ " + statement * n + "s; }); (void)r; }\n")
    return gen


def literal_members(n):
    return ("struct c { int a; };\nvoid g(struct c c, struct c *p) { int *q = (int[]){ "
            + ", ".join(f"c.a+{i}, p->a" for i in range(n)) + " }; (void)q; }\n")


def wide_operands(n):
    sum_ = "+".join(["a"] * n)
    return (f"int p[8];\nvoid g(int a, int x) {{ int s; p[{sum_}] = {sum_}; s = x ? {sum_} : {sum_};"
            f" s += x ? {sum_} : 0; (void)s; }}\n")


def index_under_subscripts(n):
    """A deep index followed by a long run of subscripts: the deeper of the two counts, and neither may crash."""
    return ("void g(int a) { extern int p" + "[1]" * n + "; (void)p[" + "+".join(["a"] * n) + "]" + "[0]" * (n - 1) + "; }\n")


def macro_arguments(n):
    return "#define f(x) x\nint v = " + "f(" * n + "1" + ")" * n + ";\n"


def type_chain(n):
    return "typedef int A0;\n" + "".join(f"typedef A{i} A{i + 1}[1];\n" for i in range(n))


def deep_designator(n):
    return type_chain(n) + f"A{n} a = {{ {'[0]' * n} = 1 }};\n"


def deep_struct_by_value(n):
    return ("typedef struct { int x; } A0;\n" + "".join(f"typedef struct {{ A{i} m; }} A{i + 1};\n" for i in range(n))
            + f"A{n} f(A{n} a) {{ return a; }}\n")


def repeated_union(n):
    """Each level holds the one below twice: classifying it for a call must not take exponential time."""
    return ("typedef int U0;\n" + "".join(f"typedef union {{ U{i} a; U{i} b; }} U{i + 1};\n" for i in range(n))
            + f"U{n} f(U{n} a) {{ return a; }}\n")


def flexible_by_value(n):
    """A struct with a flexible array member, or with a great many empty elements, passed and returned."""
    return ("struct e {}; struct l { int x; double z[]; }; struct m { int x; struct e z[4000000000u]; };\n"
            "struct l f(struct l a) { return a; }\nstruct m g(struct m a) { return a; }\n")


def typedef_chains(step, n, use):
    """Two separate chains of `n` typedefs, so that comparing their ends walks every level."""
    chains = "".join(f"typedef int {c}0;\n" + "".join(step(c, i) for i in range(n)) for c in "AB")
    return chains + use(f"A{n}", f"B{n}")


def pointer_step(c, i):
    return f"typedef {c}{i} *{c}{i + 1};\n"


def function_step(c, i):
    return f"typedef {c}{i} (*{c}{i + 1})(void);\n"


def array_step(c, i):
    return f"typedef {c}{i} {c}{i + 1}[1];\n"


def shared_function_types(n):
    """Each function type names the one below twice: comparing two such chains must not take exponential time."""
    return typedef_chains(lambda c, i: f"typedef void (*{c}{i + 1})({c}{i}, {c}{i});\n", n,
                          lambda a, b: f"extern {a} v; extern {b} v; int f({a} p, {b} q) {{ return p == q; }}\n")


# (name, source, exit codes allowed): adversarial sizes that once exhausted memory or the stack, or never ended
HOSTILE = [
    ("deep index under subscripts", index_under_subscripts(370), (0, 1)),
    ("macro arguments 100000 deep", macro_arguments(100000), (1,)),
    ("designator through 60000 array types", deep_designator(60000), (1,)),
    ("struct 100000 types deep by value", deep_struct_by_value(100000), (0, 1)),
    ("union repeated at 40 levels by value", repeated_union(40), (0, 1)),
    ("flexible and empty-element arrays by value", flexible_by_value(0), (0,)),
    # The most derivations a type may have is 2048; comparing two such types must not exhaust the stack.
    ("pointer types at the cap", typedef_chains(pointer_step, 2048, lambda a, b: f"extern {a} v; extern {b} v;\n"), (0,)),
    ("pointer types past the cap", typedef_chains(pointer_step, 2049, lambda a, b: f"extern {a} v; extern {b} v;\n"), (1,)),
    # Each level is a function and a pointer to it; `f` adds one more for itself.
    ("function types at the cap", typedef_chains(function_step, 1023,
     lambda a, b: f"extern {a} v; extern {b} v; void f({a} p, {b} q) {{ p = q; (void)(p == q); }}\n"), (0,)),
    ("function types 30000 deep", typedef_chains(function_step, 30000, lambda a, b: f"extern {a} v; extern {b} v;\n"), (1,)),
    ("function types naming each other twice, 40 levels", shared_function_types(40), (0,)),
    ("qualified array types 60000 deep", typedef_chains(array_step, 60000, lambda a, b: f"const {a} v; volatile {b} w;\n"), (1,)),
]

UNLIMITED = [
    # (name, generator, depth that must compile): no refusal below this depth; checked for crashes only
    ("binary operator chain", binary_left, 20000),
    ("#if operator chain", pp_if_chain, 20000),
    ("conditional inclusion", pp_nested_if, 1000),
    ("consecutive case labels", case_labels, 20000),        # C11 minimum: 1023 case labels
    ("sibling operator chains", sibling_groups, 370),
    ("sibling call arguments", sibling_args, 2000),
    ("if statements in a statement expression", stmt_expr("if (a<b) s++; "), 5000),
    ("assignments in a statement expression", stmt_expr("s += a+b; "), 5000),
    ("calls in a statement expression", stmt_expr("h(s+1); "), 5000),
    ("member chains in a compound literal", literal_members, 2000),
    ("wide operands of one assignment", wide_operands, 250),
]
EXCESSIVE = 20000


def compile_one(src, opt, d):
    p = os.path.join(d, "t.c")
    with open(p, "w") as f:
        f.write(src)
    r = subprocess.run([BIN, opt, "-c", p, "-o", os.path.join(d, "t.o")], capture_output=True, text=True, timeout=300)
    return r.returncode, r.stderr


def main():
    if not os.path.exists(BIN):
        print(f"FAIL no compiler at {BIN}")
        sys.exit(1)
    d = tempfile.mkdtemp(prefix="nesting-")
    try:
        for opt in OPTS:
            for name, gen, must_ok, must_refuse in CASES:
                label = f"{name} {opt}"
                rc, err = compile_one(gen(must_ok), opt, d)
                if rc != 0:
                    bad(label, f"depth {must_ok} should compile, got exit {rc}: {err[:120]}")
                else:
                    ok(f"{label}: depth {must_ok} compiles")
                rc, err = compile_one(gen(must_refuse), opt, d)
                if rc != 1 or "nested too deeply" not in err:
                    bad(label, f"depth {must_refuse} should be refused with a diagnostic, got exit {rc}: {err[:120]}")
                else:
                    ok(f"{label}: depth {must_refuse} refused with a diagnostic")
                rc, err = compile_one(gen(EXCESSIVE), opt, d)
                if rc not in (0, 1):
                    bad(label, f"depth {EXCESSIVE} crashed or hung (exit {rc})")
                else:
                    ok(f"{label}: depth {EXCESSIVE} does not crash")
            for name, gen, must_ok in UNLIMITED:
                label = f"{name} {opt}"
                rc, err = compile_one(gen(must_ok), opt, d)
                if rc != 0:
                    bad(label, f"depth {must_ok} should compile, got exit {rc}: {err[:120]}")
                else:
                    ok(f"{label}: depth {must_ok} compiles")
            for name, src, allowed in HOSTILE:
                label = f"{name} {opt}"
                rc, err = compile_one(src, opt, d)
                if rc not in allowed:
                    bad(label, f"expected exit in {allowed}, got exit {rc}: {err[:120]}")
                else:
                    ok(f"{label}: exit {rc}")
            # malformed nesting: unbalanced input is a diagnostic, not a crash
            for label, src in [
                ("unbalanced parentheses", fn("int x = ((((1)); (void)x;")),
                ("unterminated block", "void g(void) {{{\n"),
                ("unterminated conditional", fn("int x = 1 ? (1 : 2; (void)x;")),
            ]:
                rc, err = compile_one(src, opt, d)
                if rc != 1:
                    bad(f"{label} {opt}", f"expected a diagnostic (exit 1), got exit {rc}")
                else:
                    ok(f"{label} {opt}: diagnosed")
    finally:
        import shutil
        shutil.rmtree(d, ignore_errors=True)
    print(f"{passed} passed, {failed} failed")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()

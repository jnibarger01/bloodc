/* A deterministic SQL workload. Prints every result row, so two builds can be compared with cmp. */
#include <stdio.h>
#include <stdlib.h>
#include "sqlite3.h"
static long rows;
static int row(void *u, int n, char **v, char **c) { rows++; for (int i = 0; i < n; i++) printf("%s%s", i ? "|" : "", v[i] ? v[i] : "NULL"); puts(""); return 0; }
static void sum(sqlite3_context *c, int n, sqlite3_value **v) { double s = 0; for (int i = 0; i < n; i++) s += sqlite3_value_double(v[i]); sqlite3_result_double(c, s); }
static const char *sql[] = {
  "CREATE TABLE t(id INTEGER PRIMARY KEY, a INT, b TEXT, c REAL, d BLOB); CREATE INDEX ti ON t(a, b)",
  "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<20000) INSERT INTO t SELECT i, (i*7919)%1009, printf('%05x-%d', i*31, i%13), i/7.0, substr(hex(i*i),1,6) FROM n",
  "SELECT count(*), sum(a), round(avg(c),9), min(b), max(b), total(length(d)) FROM t",
  "SELECT a, count(*), group_concat(id, ',') FROM t WHERE a BETWEEN 100 AND 104 GROUP BY a HAVING count(*)>2 ORDER BY a DESC",
  "SELECT x.id, y.id FROM t x JOIN t y ON x.a=y.a AND x.id<y.id WHERE x.id<40 ORDER BY 1,2 LIMIT 30",
  "SELECT id, sum(a) OVER (ORDER BY id ROWS 3 PRECEDING), rank() OVER (PARTITION BY a%5 ORDER BY b) FROM t WHERE id%997=0",
  "BEGIN; UPDATE t SET c=c*1.1, b=upper(b) WHERE a%3=0; DELETE FROM t WHERE id%11=0; SAVEPOINT s; DELETE FROM t; ROLLBACK TO s; COMMIT",
  "SELECT count(*), sum(a), printf('%.12g', sum(c)) FROM t; PRAGMA integrity_check; VACUUM; PRAGMA page_count",
  "SELECT 1e308*10, -1/0.0, 9223372036854775807+0, 9223372036854775807+1, 0.1+0.2, 1.7976931348623157e308, 5e-324, 123456789012345678, CAST('1.5e3x' AS REAL), 7%-3, -7/2, 1<<62, ~5",
  "SELECT json_extract('{\"a\":[1,2.5,{\"b\":\"x\"}]}','$.a[2].b'), json_group_array(id) FROM t WHERE id<20",
  "SELECT datetime(1700000000,'unixepoch','+1 month','weekday 1'), strftime('%J %s %w','2026-12-26'), julianday('2000-01-01')",
  "SELECT mysum(1,2.5,'3'), quote(x'00ff'), 'aXb' LIKE 'A_B', 'abc' GLOB 'a[a-c]*', unicode('\xe2\x82\xac'), substr('h\xc3\xa9llo',2,3), instr('hello','ll')",
  "SELECT nosuch FROM t", "INSERT INTO t(id) VALUES(1)", "EXPLAIN QUERY PLAN SELECT * FROM t WHERE a=5 AND b>'1'",
};
int main(void) {
  sqlite3 *db; char *e; if (sqlite3_open(":memory:", &db)) return 1;
  sqlite3_create_function(db, "mysum", -1, SQLITE_UTF8, 0, sum, 0, 0);
  for (unsigned i = 0; i < sizeof sql / sizeof *sql; i++) { printf("-- %u\n", i); e = 0; int r = sqlite3_exec(db, sql[i], row, 0, &e); if (r) printf("error %d: %s\n", r, e); sqlite3_free(e); }
  printf("%s rows=%ld close=%d\n", sqlite3_libversion(), rows, sqlite3_close(db)); return 0;
}

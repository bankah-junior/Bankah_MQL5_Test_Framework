"""Tests for bankah_coverage.py  -  run:  python -m unittest tools/test_bankah_coverage.py -v"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bankah_coverage as bc


def slurp(path):
    with open(path, newline="", encoding="utf-8") as handle:
        return handle.read()


def instrument(src):
    return bc.instrument_source(src, "Bankah/Sample.mqh", 0)


class InstrumentTests(unittest.TestCase):
    def test_function_body_gets_a_hit(self):
        out, points = instrument("double Twice(double v)\n{\n   return v * 2;\n}\n")
        self.assertEqual(len(points), 1)
        self.assertEqual(points[0]["function"], "Twice")
        self.assertEqual(points[0]["kind"], "function")
        self.assertIn("{ BankahCoverageHit(0);", out)

    def test_braceless_guard_clause_is_wrapped_as_a_branch(self):
        out, points = instrument("int F(int a)\n{\n   if(a < 0) return 0;\n   return a;\n}\n")
        kinds = [p["kind"] for p in points]
        self.assertEqual(kinds, ["function", "branch"])
        self.assertIn("if(a < 0) { BankahCoverageHit(1); return 0; }", out)

    def test_braced_if_and_else_each_get_a_branch(self):
        src = "void F(int a)\n{\n   if(a > 0)\n   {\n      Print(1);\n   }\n   else\n   {\n      Print(2);\n   }\n}\n"
        _, points = instrument(src)
        self.assertEqual([p["label"] for p in points], ["function", "if", "else"])

    def test_else_if_is_not_double_wrapped(self):
        src = "void F(int a)\n{\n   if(a > 0) Print(1);\n   else if(a < 0) Print(2);\n   else Print(3);\n}\n"
        out, points = instrument(src)
        self.assertEqual([p["label"] for p in points], ["function", "if", "if", "else"])
        self.assertNotIn("else { BankahCoverageHit(2); if", out)
        self.assertEqual(out.count("{"), out.count("}"))

    def test_class_methods_constructors_and_initializer_lists(self):
        src = ("class CFoo : public IBar\n{\nprivate:\n   int m_a;\npublic:\n"
               "   CFoo(const int a) : m_a(a), m_b(2) { m_a++; }\n"
               "   ~CFoo() { }\n"
               "   int Get() const { return m_a; }\n};\n")
        _, points = instrument(src)
        self.assertEqual([p["function"] for p in points], ["CFoo::CFoo", "CFoo::~CFoo", "CFoo::Get"])

    def test_access_label_before_method_does_not_confuse_detection(self):
        src = "class C\n{\npublic:\n   int Get() { return 1; }\n};\n"
        _, points = instrument(src)
        self.assertEqual([p["function"] for p in points], ["C::Get"])

    def test_out_of_class_definition_keeps_qualified_name(self):
        _, points = instrument("int CFoo::Get() const { return 1; }\n")
        self.assertEqual(points[0]["function"], "CFoo::Get")

    def test_enums_structs_interfaces_and_initializers_are_not_functions(self):
        src = ("enum E { A = 0, B };\nstruct S { int x; };\ninterface I { bool Ping(); };\n"
               "double table[] = {1.0, 2.0};\nint Real() { return 1; }\n")
        _, points = instrument(src)
        self.assertEqual([p["function"] for p in points], ["Real"])

    def test_braces_in_strings_comments_and_macros_are_ignored(self):
        src = ('#define OPEN {\n// { not a block\n/* { */\nstring Text() { return "{ ( "; }\n')
        out, points = instrument(src)
        self.assertEqual(len(points), 1)
        self.assertTrue(out.startswith(bc.COVERAGE_INCLUDE))

    def test_switch_body_is_not_given_a_hit_before_the_first_case(self):
        src = "int F(int a)\n{\n   switch(a)\n   {\n      case 1: return 1;\n   }\n   return 0;\n}\n"
        out, points = instrument(src)
        self.assertEqual(len(points), 1)
        self.assertIn("switch(a)\n   {\n", out)

    def test_coverage_off_region_is_skipped(self):
        src = "int A() { return 1; }\n// coverage:off\nint B() { return 2; }\n// coverage:on\nint C() { return 3; }\n"
        _, points = instrument(src)
        self.assertEqual([p["function"] for p in points], ["A", "C"])

    def test_line_numbers_inside_the_file_do_not_move(self):
        src = "int A()\n{\n   if(1)\n      return 1;\n   return 0;\n}\n"
        out, points = instrument(src)
        self.assertEqual(out.count("\n"), src.count("\n") + 1)   # only the include line is new
        self.assertEqual([p["line"] for p in points], [1, 3])

    def test_unbalanced_braces_raise(self):
        with self.assertRaises(bc.ParseError):
            instrument("int A() { return 1;\n")

    def test_file_without_functions_is_returned_unchanged(self):
        src = "#define X 1\n"
        out, points = instrument(src)
        self.assertEqual(out, src)
        self.assertEqual(points, [])

    def test_crlf_files_keep_crlf(self):
        out, _ = instrument("int A()\r\n{\r\n   return 1;\r\n}\r\n")
        self.assertTrue(out.startswith(bc.COVERAGE_INCLUDE + "\r\n"))


class ReportTests(unittest.TestCase):
    points = [
        {"id": 0, "file": "Bankah/A.mqh", "function": "A", "kind": "function", "line": 1, "label": "function"},
        {"id": 1, "file": "Bankah/A.mqh", "function": "A", "kind": "branch", "line": 2, "label": "if"},
        {"id": 2, "file": "Bankah/B.mqh", "function": "B", "kind": "function", "line": 1, "label": "function"},
    ]

    def test_summary_percentages(self):
        files, total, overall = bc.summarize(self.points, {0: 3, 2: 1})
        self.assertEqual(total["function"], [2, 2])
        self.assertEqual(total["branch"], [0, 1])
        self.assertAlmostEqual(overall, 66.666, places=2)
        self.assertEqual(files["Bankah/A.mqh"]["branch"], [0, 1])

    def test_text_report_lists_uncovered_points(self):
        files, total, overall = bc.summarize(self.points, {0: 1, 2: 1})
        self.assertIn("NOT COVERED branch", bc.text_report(files, total, overall))

    def test_jacoco_xml_has_method_and_branch_counters(self):
        files, total, _ = bc.summarize(self.points, {0: 1})
        xml = bc.jacoco_xml_report(files, total)
        self.assertIn('<counter type="METHOD" missed="1" covered="1"/>', xml)
        self.assertIn('<counter type="BRANCH" missed="1" covered="0"/>', xml)

    def test_manifest_header_defines_every_point(self):
        header = bc.build_manifest_header(self.points)
        self.assertEqual(header.count("g_coverage.DefinePoint("), 3)
        self.assertIn("void BankahCoverageRegisterManifest()", header)


def slurp(path):
    with open(path, newline="") as handle:
        return handle.read()


class HtmlAndDoctorTests(unittest.TestCase):
    def test_html_report_writes_index_and_file_pages(self):
        points = ReportTests.points
        files, total, overall = bc.summarize(points, {0: 2, 2: 1})
        with tempfile.TemporaryDirectory() as out:
            include = os.path.join(out, "MQL5", "Include")
            os.makedirs(include)
            bc.html_report(files, total, overall, include, os.path.join(out, "state"), os.path.join(out, "rep"))
            index = slurp(os.path.join(out, "rep", "index.html"))
            self.assertIn("Code coverage", index)
            self.assertIn("files/Bankah__A.mqh.html", index)
            self.assertTrue(os.path.exists(os.path.join(out, "rep", "files", "Bankah__B.mqh.html")))

    def test_doctor_flags_uninstrumented_code(self):
        with tempfile.TemporaryDirectory() as root:
            include = os.path.join(root, "MQL5", "Include")
            os.makedirs(os.path.join(include, "Bankah"))
            self.assertEqual(bc.main(["doctor", "--include-dir", include]), 4)


class RoundTripTests(unittest.TestCase):
    def test_instrument_then_restore_returns_identical_files(self):
        with tempfile.TemporaryDirectory() as root:
            include = os.path.join(root, "MQL5", "Include")
            os.makedirs(os.path.join(include, "Bankah", "Test"))
            source = "double F(double a)\n{\n   if(a < 0) return 0.0;\n   return a;\n}\n"
            stub = "// stub\nvoid BankahCoverageRegisterManifest() {}\n"
            with open(os.path.join(include, "Bankah", "F.mqh"), "w", newline="") as h:
                h.write(source)
            with open(os.path.join(include, "Bankah", "Test", "BankahCoverageManifest.mqh"), "w", newline="") as h:
                h.write(stub)

            self.assertEqual(bc.main(["instrument", "--include-dir", include]), 0)
            instrumented = slurp(os.path.join(include, "Bankah", "F.mqh"))
            self.assertIn("BankahCoverageHit", instrumented)
            self.assertEqual(bc.main(["instrument", "--include-dir", include]), 1)   # refuses twice
            self.assertEqual(bc.main(["status", "--include-dir", include]), 3)

            self.assertEqual(bc.main(["restore", "--include-dir", include]), 0)
            self.assertEqual(slurp(os.path.join(include, "Bankah", "F.mqh")), source)
            self.assertEqual(slurp(os.path.join(include, "Bankah", "Test", "BankahCoverageManifest.mqh")), stub)
            self.assertEqual(bc.main(["status", "--include-dir", include]), 0)


if __name__ == "__main__":
    unittest.main()

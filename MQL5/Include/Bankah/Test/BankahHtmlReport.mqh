//+------------------------------------------------------------------+
//| BankahHtmlReport.mqh - styles and helpers for the HTML report    |
//| Output is one self-contained .html file (no internet needed);    |
//| it follows the system light/dark theme.                          |
//+------------------------------------------------------------------+
#ifndef BANKAH_HTML_REPORT_MQH
#define BANKAH_HTML_REPORT_MQH

#include <Bankah/Test/BankahCoverage.mqh>

string BankahHtmlEscape(const string text)
{
   string s = text;
   StringReplace(s, "&", "&amp;");
   StringReplace(s, "<", "&lt;");
   StringReplace(s, ">", "&gt;");
   StringReplace(s, "\"", "&quot;");
   return s;
}

// Writes text as UTF-8 (FILE_ANSI would break non-ASCII characters in test names).
bool BankahWriteUtf8File(const string fileName, const string text)
{
   int handle = FileOpen(fileName, FILE_WRITE | FILE_BIN | FILE_COMMON);
   if(handle == INVALID_HANDLE)
   {
      Print("BankahTest: cannot write '", fileName, "', error ", GetLastError());
      return false;
   }
   uchar bytes[];
   int size = StringToCharArray(text, bytes, 0, WHOLE_ARRAY, CP_UTF8);
   if(size > 1) FileWriteArray(handle, bytes, 0, size - 1);   // drop the terminating zero
   FileClose(handle);
   return true;
}

string BankahCoverageCssClass(const double percent)
{
   if(percent >= 80.0) return "good";
   if(percent >= 50.0) return "warn";
   return "low";
}

string BankahHtmlStyles()
{
   string css = "";
   StringAdd(css, ":root{--bg:#f4f6fa;--card:#fff;--text:#1b2230;--muted:#6a7488;--border:#e3e7ef;--pass:#16a34a;--fail:#dc2626;--skip:#d97706;--accent:#3b6cf6}");
   StringAdd(css, "@media (prefers-color-scheme:dark){:root{--bg:#0e1117;--card:#161b24;--text:#e8ecf4;--muted:#8b95aa;--border:#262d3c;--pass:#34d399;--fail:#f87171;--skip:#fbbf24;--accent:#6b8cff}}");
   StringAdd(css, "*{box-sizing:border-box}");
   StringAdd(css, "body{margin:0;font:14px/1.5 -apple-system,Segoe UI,Roboto,Helvetica,Arial,sans-serif;background:var(--bg);color:var(--text)}");
   StringAdd(css, ".wrap{max-width:1040px;margin:0 auto;padding:24px 20px 56px}");
   StringAdd(css, ".hero{border-radius:18px;padding:28px 30px;color:#fff;background:linear-gradient(135deg,var(--a),var(--b));box-shadow:0 10px 30px rgba(0,0,0,.14)}");
   StringAdd(css, ".hero.ok{--a:#16a34a;--b:#0f766e}.hero.bad{--a:#dc2626;--b:#9f1239}");
   StringAdd(css, ".hero h1{margin:0 0 4px;font-size:28px;letter-spacing:-.02em}.hero p{margin:0;opacity:.88}");
   StringAdd(css, ".cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:12px;margin:18px 0 14px}");
   StringAdd(css, ".card{background:var(--card);border:1px solid var(--border);border-radius:12px;padding:14px 16px}");
   StringAdd(css, ".card b{display:block;font-size:26px;line-height:1.15;font-variant-numeric:tabular-nums}");
   StringAdd(css, ".card span{color:var(--muted);font-size:11px;text-transform:uppercase;letter-spacing:.07em}");
   StringAdd(css, ".card.p b{color:var(--pass)}.card.f b{color:var(--fail)}.card.s b{color:var(--skip)}");
   StringAdd(css, ".stack{display:flex;height:10px;border-radius:99px;overflow:hidden;background:var(--border);margin:0 0 22px}");
   StringAdd(css, ".stack i{display:block}.stack .p{background:var(--pass)}.stack .f{background:var(--fail)}.stack .s{background:var(--skip)}");
   StringAdd(css, ".toolbar{display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin:0 0 14px}");
   StringAdd(css, ".toolbar button{border:1px solid var(--border);background:var(--card);color:var(--text);padding:6px 14px;border-radius:99px;cursor:pointer;font:inherit}");
   StringAdd(css, ".toolbar button.on{background:var(--accent);border-color:var(--accent);color:#fff}");
   StringAdd(css, ".toolbar input{flex:1;min-width:170px;border:1px solid var(--border);background:var(--card);color:var(--text);padding:7px 14px;border-radius:99px;font:inherit}");
   StringAdd(css, "details.suite,.panel{background:var(--card);border:1px solid var(--border);border-radius:12px;margin:0 0 12px;overflow:hidden}");
   StringAdd(css, "details.suite>summary{cursor:pointer;list-style:none;display:flex;align-items:center;gap:10px;padding:12px 16px;font-weight:600}");
   StringAdd(css, "details.suite>summary::-webkit-details-marker{display:none}");
   StringAdd(css, "details.suite>summary:before{content:'>';color:var(--muted);transition:transform .15s;display:inline-block}");
   StringAdd(css, "details.suite[open]>summary:before{transform:rotate(90deg)}");
   StringAdd(css, ".grow{flex:1}.muted{color:var(--muted)}.small{font-size:12px}");
   StringAdd(css, ".badge{display:inline-block;border-radius:99px;padding:1px 10px;font-size:11px;font-weight:700;letter-spacing:.04em}");
   StringAdd(css, ".badge.p{background:rgba(22,163,74,.15);color:var(--pass)}.badge.f{background:rgba(220,38,38,.15);color:var(--fail)}.badge.s{background:rgba(217,119,6,.16);color:var(--skip)}");
   StringAdd(css, "table{width:100%;border-collapse:collapse}td{padding:8px 16px;border-top:1px solid var(--border);vertical-align:top}");
   StringAdd(css, "td.st{width:1%;white-space:nowrap}td.time{width:1%;white-space:nowrap;text-align:right;color:var(--muted);font-variant-numeric:tabular-nums}");
   StringAdd(css, "tr.msg td{background:rgba(220,38,38,.07)}tr.skipmsg td{color:var(--muted)}");
   StringAdd(css, "pre{margin:0;white-space:pre-wrap;word-break:break-word;font:12.5px/1.55 Consolas,Menlo,monospace}tr.msg pre{color:var(--fail)}");
   StringAdd(css, "h2{font-size:16px;margin:28px 0 10px}code{font:12.5px Consolas,Menlo,monospace}");
   StringAdd(css, ".covhead{display:flex;flex-wrap:wrap;align-items:center;gap:16px;padding:16px}");
   StringAdd(css, ".big{font-size:30px;font-weight:800;font-variant-numeric:tabular-nums}.wide{flex:1;min-width:160px}");
   StringAdd(css, ".covrow{display:grid;grid-template-columns:1fr 170px 64px;gap:14px;align-items:center;padding:9px 16px;border-top:1px solid var(--border)}");
   StringAdd(css, ".meter{height:8px;border-radius:99px;background:var(--border);overflow:hidden}.meter i{display:block;height:100%;border-radius:99px}");
   StringAdd(css, "i.good{background:var(--pass)}i.warn{background:var(--skip)}i.low{background:var(--fail)}");
   StringAdd(css, ".pct{text-align:right;font-variant-numeric:tabular-nums;font-weight:700}.pct.good{color:var(--pass)}.pct.warn{color:var(--skip)}.pct.low{color:var(--fail)}");
   StringAdd(css, ".uncovered{margin:0;padding:10px 16px 14px 34px;border-top:1px solid var(--border)}.uncovered li{margin:2px 0}");
   StringAdd(css, ".footer{margin-top:30px;color:var(--muted);font-size:12px;text-align:center}");
   StringAdd(css, "@media (max-width:640px){.covrow{grid-template-columns:1fr 90px 54px}}");
   return css;
}

string BankahHtmlScript()
{
   string js = "";
   StringAdd(js, "var mode='all';");
   StringAdd(js, "function apply(){var q=document.getElementById('q').value.toLowerCase();");
   StringAdd(js, "document.querySelectorAll('tr.t').forEach(function(r){");
   StringAdd(js, "var ok=(mode==='all'||r.getAttribute('data-s')===mode)&&r.textContent.toLowerCase().indexOf(q)>=0;");
   StringAdd(js, "r.style.display=ok?'':'none';var m=r.nextElementSibling;");
   StringAdd(js, "if(m&&(m.className==='msg'||m.className==='skipmsg')){m.style.display=ok?'':'none';}});");
   StringAdd(js, "document.querySelectorAll('details.suite').forEach(function(d){");
   StringAdd(js, "var any=false;d.querySelectorAll('tr.t').forEach(function(r){if(r.style.display!=='none'){any=true;}});");
   StringAdd(js, "d.style.display=any?'':'none';});}");
   StringAdd(js, "function setMode(m,b){mode=m;document.querySelectorAll('.toolbar button').forEach(function(x){x.className='';});b.className='on';apply();}");
   return js;
}

// Coverage panel for the HTML report ("" when nothing is instrumented).
string BankahBuildCoverageHtmlSection(const CCoverageTracker &tracker)
{
   int total = tracker.GetDefinedPointCount();
   if(total == 0) return "";

   int    capacity = tracker.GetPointCapacity();
   double overall  = tracker.GetCoveragePercent();
   string overallClass = BankahCoverageCssClass(overall);
   string html = "";

   StringAdd(html, "<h2>Code coverage</h2><section class='panel'>");
   StringAdd(html, StringFormat("<div class='covhead'><div class='big pct %s'>%.1f%%</div>", overallClass, overall));
   StringAdd(html, StringFormat("<div class='meter wide'><i class='%s' style='width:%.1f%%'></i></div>", overallClass, overall));
   StringAdd(html, StringFormat("<div class='muted small'>Functions %d/%d &middot; Branches %d/%d</div></div>",
             tracker.GetPointCountByKind(COVERAGE_KIND_FUNCTION, true), tracker.GetPointCountByKind(COVERAGE_KIND_FUNCTION, false),
             tracker.GetPointCountByKind(COVERAGE_KIND_BRANCH, true), tracker.GetPointCountByKind(COVERAGE_KIND_BRANCH, false)));

   string files[];
   for(int i = 0; i < capacity; i++)
   {
      if(!tracker.IsPointDefined(i)) continue;
      string name = tracker.GetPointFile(i);
      bool known = false;
      for(int f = 0; f < ArraySize(files); f++)
         if(files[f] == name) { known = true; break; }
      if(!known)
      {
         ArrayResize(files, ArraySize(files) + 1);
         files[ArraySize(files) - 1] = name;
      }
   }

   for(int f = 0; f < ArraySize(files); f++)
   {
      int functionTotal = 0, functionCovered = 0, branchTotal = 0, branchCovered = 0;
      for(int i = 0; i < capacity; i++)
      {
         if(!tracker.IsPointDefined(i) || tracker.GetPointFile(i) != files[f]) continue;
         bool covered = tracker.GetHitCount(i) > 0;
         if(tracker.GetPointKind(i) == COVERAGE_KIND_FUNCTION) { functionTotal++; if(covered) functionCovered++; }
         else                                                  { branchTotal++;   if(covered) branchCovered++; }
      }
      int    all     = functionTotal + branchTotal;
      double percent = (all == 0) ? 0.0 : 100.0 * (functionCovered + branchCovered) / all;
      string css     = BankahCoverageCssClass(percent);
      StringAdd(html, StringFormat("<div class='covrow'><div><code>%s</code><div class='muted small'>functions %d/%d &middot; branches %d/%d</div></div>",
                BankahHtmlEscape(files[f]), functionCovered, functionTotal, branchCovered, branchTotal));
      StringAdd(html, StringFormat("<div class='meter'><i class='%s' style='width:%.1f%%'></i></div><div class='pct %s'>%.1f%%</div></div>",
                css, percent, css, percent));
   }

   string uncovered = "";
   int listed = 0;
   for(int i = 0; i < capacity && listed < 100; i++)
   {
      if(!tracker.IsPointDefined(i) || tracker.GetHitCount(i) > 0) continue;
      if(tracker.GetPointKind(i) != COVERAGE_KIND_FUNCTION) continue;
      StringAdd(uncovered, StringFormat("<li><code>%s:%d</code> %s</li>",
                BankahHtmlEscape(tracker.GetPointFile(i)), tracker.GetPointLine(i), BankahHtmlEscape(tracker.GetPointFunction(i))));
      listed++;
   }
   if(uncovered != "")
      StringAdd(html, "<div class='muted small' style='padding:12px 16px 0;border-top:1px solid var(--border)'>Functions never executed by the tests</div><ul class='uncovered'>" + uncovered + "</ul>");

   StringAdd(html, "</section>");
   return html;
}

#endif

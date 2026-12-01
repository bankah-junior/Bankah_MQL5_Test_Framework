//+------------------------------------------------------------------+
//| BankahCoverage.mqh - runtime half of the coverage system         |
//|                                                                  |
//| tools/bankah_coverage.py inserts BankahCoverageHit(<id>) calls   |
//| into your production code. Each call bumps a counter here. The   |
//| test runner then prints a summary and can save the counters for  |
//| the script's HTML / JaCoCo-XML report.                           |
//|                                                                  |
//| This file has no dependencies, so instrumented code can include  |
//| it without pulling in the test framework.                        |
//+------------------------------------------------------------------+
#ifndef BANKAH_COVERAGE_MQH
#define BANKAH_COVERAGE_MQH

#define COVERAGE_KIND_FUNCTION "function"
#define COVERAGE_KIND_BRANCH   "branch"

class CCoverageTracker
{
private:
   int    m_hitCounts[];
   bool   m_isDefined[];
   string m_fileNames[];
   string m_functionNames[];
   string m_kinds[];
   int    m_lineNumbers[];

   void EnsureCapacity(const int pointId)
   {
      int oldSize = ArraySize(m_hitCounts);
      if(pointId < oldSize) return;
      int newSize = pointId + 1;
      ArrayResize(m_hitCounts, newSize, 1024);
      ArrayResize(m_isDefined, newSize, 1024);
      ArrayResize(m_fileNames, newSize, 1024);
      ArrayResize(m_functionNames, newSize, 1024);
      ArrayResize(m_kinds, newSize, 1024);
      ArrayResize(m_lineNumbers, newSize, 1024);
      for(int i = oldSize; i < newSize; i++)
      {
         m_hitCounts[i]     = 0;
         m_isDefined[i]     = false;
         m_fileNames[i]     = "";
         m_functionNames[i] = "";
         m_kinds[i]         = "";
         m_lineNumbers[i]   = 0;
      }
   }

   static double ToPercent(const int covered, const int total)
   {
      return (total <= 0) ? 0.0 : 100.0 * covered / total;
   }

public:
   // Describes one instrumented point (called from the generated manifest).
   void DefinePoint(const int pointId, const string fileName, const string functionName,
                    const string kind, const int lineNumber)
   {
      if(pointId < 0) return;
      EnsureCapacity(pointId);
      m_isDefined[pointId]     = true;
      m_fileNames[pointId]     = fileName;
      m_functionNames[pointId] = functionName;
      m_kinds[pointId]         = kind;
      m_lineNumbers[pointId]   = lineNumber;
   }

   // Called by instrumented code every time a function or branch runs.
   void RecordHit(const int pointId)
   {
      if(pointId < 0) return;
      EnsureCapacity(pointId);
      m_hitCounts[pointId]++;
   }

   void ResetHits()
   {
      for(int i = 0; i < ArraySize(m_hitCounts); i++)
         m_hitCounts[i] = 0;
   }

   int GetHitCount(const int pointId) const
   {
      if(pointId < 0 || pointId >= ArraySize(m_hitCounts)) return 0;
      return m_hitCounts[pointId];
   }

   int GetDefinedPointCount() const
   {
      int count = 0;
      for(int i = 0; i < ArraySize(m_isDefined); i++)
         if(m_isDefined[i]) count++;
      return count;
   }

   int GetCoveredPointCount() const
   {
      int count = 0;
      for(int i = 0; i < ArraySize(m_isDefined); i++)
         if(m_isDefined[i] && m_hitCounts[i] > 0) count++;
      return count;
   }

   // kind: COVERAGE_KIND_FUNCTION or COVERAGE_KIND_BRANCH
   int GetPointCountByKind(const string kind, const bool coveredOnly) const
   {
      int count = 0;
      for(int i = 0; i < ArraySize(m_isDefined); i++)
      {
         if(!m_isDefined[i] || m_kinds[i] != kind) continue;
         if(coveredOnly && m_hitCounts[i] == 0) continue;
         count++;
      }
      return count;
   }

   double GetCoveragePercent() const
   {
      return ToPercent(GetCoveredPointCount(), GetDefinedPointCount());
   }

   //--- read access for report builders
   int    GetPointCapacity() const            { return ArraySize(m_isDefined); }
   bool   IsPointDefined(const int i) const   { return i >= 0 && i < ArraySize(m_isDefined) && m_isDefined[i]; }
   string GetPointFile(const int i) const     { return m_fileNames[i]; }
   string GetPointFunction(const int i) const { return m_functionNames[i]; }
   string GetPointKind(const int i) const     { return m_kinds[i]; }
   int    GetPointLine(const int i) const     { return m_lineNumbers[i]; }

   void PrintSummary() const
   {
      int total = GetDefinedPointCount();
      if(total == 0) return;

      Print("========================================");
      Print("BANKAH CODE COVERAGE");
      Print(StringFormat("Overall: %.2f%% (%d of %d points)", GetCoveragePercent(), GetCoveredPointCount(), total));
      Print(StringFormat("Functions: %d of %d | Branches: %d of %d",
                         GetPointCountByKind(COVERAGE_KIND_FUNCTION, true),
                         GetPointCountByKind(COVERAGE_KIND_FUNCTION, false),
                         GetPointCountByKind(COVERAGE_KIND_BRANCH, true),
                         GetPointCountByKind(COVERAGE_KIND_BRANCH, false)));

      string files[];
      for(int i = 0; i < ArraySize(m_isDefined); i++)
      {
         if(!m_isDefined[i]) continue;
         bool known = false;
         for(int f = 0; f < ArraySize(files); f++)
            if(files[f] == m_fileNames[i]) { known = true; break; }
         if(!known)
         {
            ArrayResize(files, ArraySize(files) + 1);
            files[ArraySize(files) - 1] = m_fileNames[i];
         }
      }

      for(int f = 0; f < ArraySize(files); f++)
      {
         int fileTotal = 0, fileCovered = 0;
         for(int i = 0; i < ArraySize(m_isDefined); i++)
         {
            if(!m_isDefined[i] || m_fileNames[i] != files[f]) continue;
            fileTotal++;
            if(m_hitCounts[i] > 0) fileCovered++;
         }
         Print(StringFormat("  %s: %.1f%% (%d/%d)", files[f], ToPercent(fileCovered, fileTotal), fileCovered, fileTotal));
      }

      int listed = 0;
      for(int i = 0; i < ArraySize(m_isDefined) && listed < 50; i++)
      {
         if(!m_isDefined[i] || m_hitCounts[i] > 0 || m_kinds[i] != COVERAGE_KIND_FUNCTION) continue;
         Print(StringFormat("  NOT COVERED function: %s:%d %s", m_fileNames[i], m_lineNumbers[i], m_functionNames[i]));
         listed++;
      }
      Print("========================================");
   }

   // Writes "id,hits" lines to MQL5/Files/Common/<fileName> for bankah_coverage.py report.
   // Returns false (and writes nothing) when no code is instrumented, so you never get a silent empty file.
   bool WriteHitData(const string fileName) const
   {
      if(GetDefinedPointCount() == 0)
      {
         Print("BankahCoverage: NOT saving '", fileName, "' - no instrumented code was registered. ",
               "Run 'bankah_coverage.py instrument', then RECOMPILE the test script/EA, then run it again.");
         return false;
      }
      int handle = FileOpen(fileName, FILE_WRITE | FILE_TXT | FILE_ANSI | FILE_COMMON);
      if(handle == INVALID_HANDLE)
      {
         Print("BankahCoverage: cannot write '", fileName, "', error ", GetLastError());
         return false;
      }
      for(int i = 0; i < ArraySize(m_isDefined); i++)
         if(m_isDefined[i])
            FileWriteString(handle, IntegerToString(i) + "," + IntegerToString(m_hitCounts[i]) + "\r\n");
      FileClose(handle);
      return true;
   }
};

CCoverageTracker g_coverage;   // shared tracker

// The call that bankah_coverage.py inserts into instrumented code.
void BankahCoverageHit(const int pointId)
{
   g_coverage.RecordHit(pointId);
}

#endif

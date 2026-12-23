#!/bin/sh
# Builds sluaint with the files an automatic sync just changed and says what the change does.
#
#   sh .github/sync-check.sh LABEL
#
# LABEL is the version the build reports (definitions-check, engine-check). The verdict goes to
# GITHUB_OUTPUT as state=:
#   unchanged  every test passes as it is: nothing sluaint reports changed
#   reports    the tests pass once the reports of the third-party corpus and the code table are
#              regenerated, which this script then leaves in the working tree
#   broken     the build fails, or the tests still fail
# It writes sync-diff.txt (what changed in the generated files) and sync-tests.txt (the end of the
# last test run) for the pull request, and always exits 0: a sync that needs work still gets its
# pull request, which is where the fix goes.
label="${1:-sync-check}"
export SLUAINT=build/sluaint
export SLUAINT_REQUIRED=1
: > sync-diff.txt
: > sync-tests.txt

tests() {
  python3 -m unittest discover -s tests -p 'test_*.py' > sync-tests-run.txt 2>&1
  status=$?
  tail -n 60 sync-tests-run.txt > sync-tests.txt
  return $status
}

state=broken
if cmake -B build -DCMAKE_BUILD_TYPE=Release "-DSLUAINT_VERSION=$label" > sync-build.txt 2>&1 &&
   cmake --build build --target sluaint --parallel 4 >> sync-build.txt 2>&1; then
  if tests; then
    state=unchanged
  else
    python3 tools/import_examples.py --refresh-expected >> sync-build.txt 2>&1
    python3 tools/gen_error_codes.py >> sync-build.txt 2>&1
    if tests; then
      state=reports
    fi
  fi
else
  # a parallel build goes on after the error: show the errors first, then where the build stopped
  {
    grep -n -E '(^|[^a-zA-Z])(error|Error|FAILED|fatal)([^a-zA-Z]|$)' sync-build.txt | head -n 25
    echo "..."
    tail -n 15 sync-build.txt
  } > sync-tests.txt
fi

git diff --stat -- tests/corpus skills wiki examples | tail -n 40 > sync-diff.txt
git diff -- 'tests/corpus/**/*.expected' skills wiki | head -n 300 >> sync-diff.txt
rm -f sync-tests-run.txt sync-build.txt
echo "state: $state"
if [ -n "$GITHUB_OUTPUT" ]; then
  echo "state=$state" >> "$GITHUB_OUTPUT"
fi
exit 0

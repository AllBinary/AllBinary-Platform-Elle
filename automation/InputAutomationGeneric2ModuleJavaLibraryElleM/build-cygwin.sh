#!/usr/bin/env bash

# Own converter and runtime (2026-12): the Elle files now come from the Elle converter's own XSL (converter/elle),
# not from the Goose output translated as said below, and the runtime class files in workelle J2SEForElleLibraryElleM are
# Elle source (the Goose route that first made them is retired: planned_language_build/elle/retired_goose_route).
# Checks the Elle files the Elle converter generated (Kit's build-cygwin.sh structure). The files were once the Goose converter's
# output translated to Elle, so a project is one program like Goose: the runtime (allbinary_elle.c, allbinary_java.le and
# the class files), the Elle of the dependencies (META-INF/elle/src of their jars) and this project are one tree
# (ElleProgramGenerator reads the folders in that order, a later file replacing an earlier one of the same path, as a cp -R
# of them would; nothing is copied or deleted) and ElleProgramGenerator writes jprogram.le (external fn declarations of
# allbinary_elle.c, class id constants, every file, method dispatchers, field accessors, jisa, jclassname, the entry main
# running every static initializer, and stubs for members of classes of dependencies Maven does not add, which are
# reported). The check:
# - ElleProgramGenerator: a missing class, an unresolved member (method, field, inherited or unqualified name), a function
#   no file and not the C part defines, or a function defined twice fails,
# - gcc compiles the C part (allbinary_elle.c), ellec (acquitelol/elle, built in WSL Ubuntu with Rust nightly, QBE backend)
#   compiles the program (an undefined variable or function, a wrong argument count, a syntax error fail; QBE checks its
#   IR) and links it with the C object and libm (an undefined function fails),
# - the program runs: every static initializer (an exception nothing caught or a runtime error fails). Tier 3 (-clinits):
#   every static initializer of the program runs in class order; one that leaves a Java exception is reported ("Elle static
#   initializer X left exception E") and reset, and the final "Elle static initializers run: N (K left an exception)" line
#   is required (ellec.log); a gcc/ellec error, a runtime error or a nonzero exit (System.exit) fails.
# gcc, ellec and the program run in WSL (wsl.exe -d Ubuntu-26.04, elle_wsl_check.sh); the generator runs here (Windows
# Java).
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
# The ellec executable inside WSL (a Linux path, used as it is)
compiler="$6"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/elle/ElleProgramGenerator.java"
wsl_check="/mnt/g/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/elle/elle_wsl_check.sh"
wsl="/cygdrive/c/Windows/System32/wsl.exe"
distribution="${ELLE_WSL_DISTRIBUTION:-Ubuntu-26.04}"

if [ ! -d "$source_dir" ]; then
    echo "No Elle sources: $source_dir"
    exit 0
fi

mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$object_dir"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
echo "Elle files: $(find "$source_dir" -type f -name '*.le' | wc -l)"

# The folders of the program in order (a later folder's file replaces an earlier one's of the same path)
folders=("$(cygpath -m "$runtime_dir")")
if [ -d "$dependency_dir/src" ]; then
    folders+=("$(cygpath -m "$dependency_dir/src")")
fi
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# functions (a superset satisfies code written against the smaller one), as for Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $list, $modules_windows) = @ARGV;
        open(LIST, ">", $list) or die "can not write $list";
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /\.le$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            # Elle functions are "fn name(" (Tier 3 2026-12-09: this counted Kit\x27s "function " lines, so every count was 0
            # and the first module won instead of the superset, unlike Kit)
            while (my $line = <$in>) { $count++ if $line =~ /^fn /; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "Elle duplicate file $relative: using $best (of @list)\n";
            print LIST "$relative\t$modules_windows/$best/$relative\n";
        }
        close(LIST);
    ' "$dependency_dir/modules" "$object_dir/duplicates.txt" "$(cygpath -m "$dependency_dir/modules")"
    folders+=("-filelist=$(cygpath -m "$object_dir/duplicates.txt")")
fi
folders+=("$(cygpath -m "$source_dir")")

generated="$(java -Xmx2g "$generator" "-program=$(cygpath -m "$object_dir/jprogram.le")" -clinits "${folders[@]}")" || { echo "$generated"; exit 1; }
echo "$generated" | grep -v '^Elle program: same name interface'
cp "$runtime_dir/allbinary_elle.c" "$object_dir/allbinary_elle.c"
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^// j(class|interface) [A-Za-z0-9_]+" "$object_dir/jprogram.le" | sed 's/^.* //' | sort -u > "$object_dir/defined.txt"

# gcc, ellec and the run in WSL: the object dir as a WSL path (G:/x -> /mnt/g/x)
windows_object_dir="$(cygpath -m "$object_dir")"
drive="$(echo "${windows_object_dir:0:1}" | tr 'A-Z' 'a-z')"
wsl_object_dir="/mnt/$drive${windows_object_dir:2}"
# A bounded wait: a WSL that stops answering (its VM restarted) fails the module instead of blocking the build
timeout "${ELLE_WSL_TIMEOUT:-900}" "$wsl" -d "$distribution" -- bash "$wsl_check" "$wsl_object_dir" "$artifact" "$compiler" "${compiler_flags[@]}" > "$object_dir/wsl.out" 2>&1
status=$?
tr -d '\000' < "$object_dir/wsl.out" | grep -v -i -E 'hyper-v|mirrored|dns tunn|^wsl:|Falling back to NAT'
errors=0
if [ "$status" != "0" ]; then
    errors=$((errors + 1))
fi
# A class no file of the program defines (an optional dependency of a dependency or a Java library class the runtime
# does not have), a member the program does not have, or a function defined twice: the module fails, so the dependency is
# added or the converter is fixed
stubbed="$(echo "$generated" | grep -c -E '^Elle (missing class|unresolved|duplicate):')"
errors=$((errors + stubbed))
if [ "$errors" = "0" ]; then
    echo "Elle compiled: $artifact"
    exit 0
fi
echo "Elle errors: $errors (gcc/ellec/run exit $status)"
echo "Elle build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0

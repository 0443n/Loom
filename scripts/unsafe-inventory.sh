#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
P='Unsafe[A-Za-z]*Pointer|withUnsafe|unsafeBitCast|unsafeDowncast|Unmanaged|assumingMemoryBound|bindMemory|withMemoryRebound|unsafeAddress|unsafelyUnwrapped|\.allocate\(|ManagedBuffer|nonisolated\(unsafe\)|@exclusivity\(unchecked\)|loadUnaligned|storeBytes|copyMemory|withContiguousStorageIfAvailable|withContiguousMutableStorageIfAvailable|\.baseAddress'
for d in Sources/*/; do
  n=$(grep -rE "$P" "$d" --include='*.swift' | wc -l | tr -d ' ')
  [ "$n" != 0 ] && echo "$n $(basename "$d")"
done | sort -rn
grep -rn 'exclusivity\|unsafeFlags\|Ounchecked' Sources Package.swift
for d in Sources/*/; do
  n=$(find "$d" -type f \( -name '*.c' -o -name '*.h' -o -name '*.m' -o -name '*.mm' -o -name '*.cpp' -o -name '*.cc' \) -exec cat {} + | wc -l | tr -d ' ')
  [ "$n" != 0 ] && echo "$n $(basename "$d") (C, C++ or Objective-C)"
done | sort -rn

---
name: madar-coding
description: >-
  Modern Ring and Madar (مدار) coding standards, Hungarian naming conventions,
  and syntax templates (f-strings, list comprehensions, slicing, dour JIT loops,
  default arguments, OOP classes, error handling, and inline documentation).
  Use when writing, refactoring, or reviewing .ring files in the Madar project.
---

# Madar & Ring Modern Coding Standards

Follow these conventions when writing or refactoring `.ring` code in `G:\RingProject\Madar`.

## Variable Naming Conventions (Hungarian Prefixes)
- `c`: Strings (`cName`, `cFilePath`, `cQuery`)
- `n`: Numbers / Integers / Floats (`nIndex`, `nCount`, `nLimit`)
- `a`: Lists / Arrays (`aItems`, `aRecords`, `aMatrix`)
- `o`: Objects / Class Instances (`oModel`, `oPipeline`, `oAgent`)
- `b`: Booleans (`bIsValid`, `bEnableGPU`, `bIsActive`)

## Conditionals
```ring
# Simple conditional
if condition {
    # code
}

# Multiple conditionals
if condition {
    # code
elseif condition
    # code
else
    # code
}

# Switch statement
switch value
On 1
    # code
On 2
    # code
other
    # code
off
```

## Loops
```ring
# For loop with step
for i = 1 to 10 step 2 {
    # code
}

# While loop
while condition {
    # code
}

# For-In loop for lists
for x in aList {
    # code
}
```

## Modern Madar Syntax

### Formatted String Literals (f-strings)
```ring
? f"User: {cUserName} | Score: {nScore} | Active: {bIsValid}"
```

### List Comprehensions & Advanced Slicing
```ring
# Python-style list comprehension with condition
aSquares = [x * x for x in aList if x > 2]

# Slicing with strides and negative indexing
aSubList = aList[1:5]
cReversed = cText[::-1]
nLastItem = aList[-1]
```

### High-Performance Numerical Loops (`dour` Auto-JIT)
```ring
# 'dour' triggers SLJIT machine code compilation for intensive loops
dour i = 1 to 1000000 {
    nSum += i * i
}
```

### Functions with Default Arguments
```ring
func startServer(cHost = "127.0.0.1", nPort = 8080, bVerbose = false) {
    if bVerbose {
        ? f"Starting server on {cHost}:{nPort}..."
    }
    # Implementation
}
```

### Object-Oriented Design (Classes & Encapsulation)
```ring
class DataProcessor {
    # Public properties
    cDatasetName = "Default"

    func init(cName) {
        cDatasetName = cName
    }

    func process(aData) {
        return [x * 2 for x in aData]
    }

    private
    # Private properties and helper methods
    nCacheSize = 1024

    func clearCache() {
        # Private maintenance
    }
}
```

### Safe Error Handling
```ring
try {
    oFile = fopen(cFilePath, "r")
catch
    ? f"Error caught: {cCatchError}"
}
```

### Inline Function Documentation
```ring
/*
* Function: computeMetrics
* Description: Computes analytical metrics over a numerical tensor.
* Inputs: aTensor (RingTensor), cMetricType (String)
* Outputs: Number or Float list containing computed results.
*/
func computeMetrics(aTensor, cMetricType) {
    # Implementation
}
```

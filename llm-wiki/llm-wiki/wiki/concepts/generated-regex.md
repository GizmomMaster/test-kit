---
type: concept
title: GeneratedRegex
description: Source-generated regex (C# 11+). Compile-time regex для производительности валидации.
tags: [csharp, generated-regex, validation, source-generator]
updated: 2026-07-17
sources:
  - topics/coding-standards.md
---

# GeneratedRegex

`GeneratedRegex` — source-generated regex (C# 11+) для валидации.

## Использование

```csharp
internal sealed partial class MyValidator {
    [GeneratedRegex("^[A-Z]{3}$", RegexOptions.Compiled)]
    private static partial Regex IsoCurrencyCode();

    public MyValidator() {
        RuleFor(x => x.Currency).Must(c => IsoCurrencyCode().IsMatch(c));
    }
}
```

## Преимущества

- Compile-time генерация regex — нет накладных расходов во время выполнения
- Используется в FluentValidation rules для валидации форматов

См. также: [[concepts/validation-filter]], [[topics/coding-standards.md]]

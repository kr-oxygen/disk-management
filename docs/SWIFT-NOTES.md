# Swift for people who know C# and React

Extended as new things appear in the project.

## Language

| Swift | Counterpart | Note |
|---|---|---|
| `let` / `var` | `const` / `let` in JS | Use `let` by default |
| `String?` | `string?` in C# | The compiler does not let you use the value without a check |
| `if let x = y { }` | `if (y is { } x)` | Checks for `nil` and unwraps |
| `guard let x = y else { return }` | early `return` | After it, `x` definitely exists |
| `struct` | `struct` in C# | Copied on assignment; the default choice in Swift |
| `class` | `class` | Passed by reference |
| `protocol` | `interface` | |
| `extension` | extension methods | |
| `enum` with data | discriminated union in TS | `case failed(String)` |
| `defer { }` | `finally` | Runs when leaving the block |
| `throws`, `try`, `do/catch` | exceptions | A call that can fail is always marked with `try` |
| `async` / `await` | the same | |
| `actor` | a class with a built-in lock | Protects data from races |
| `Task.detached { }` | `Task.Run` | Moves long work off the UI thread |
| `Task.checkCancellation()` | `token.ThrowIfCancellationRequested()` | No token to pass: the task already has one |
| `Sendable` | none | “Safe to hand to another thread”, checked by the compiler |
| `NSCondition` | `Monitor` (`lock`, `Wait`, `PulseAll`) | A lock that can wait for an event |
| `return` inside `{ }` | the same in a lambda | Leaves only the block, not the enclosing function |
| `inout`, `&x` | `ref` | The function changes the caller's variable |
| `@MainActor` | UI thread (`Dispatcher`) | The interface is changed only here |
| `{ $0.size }` | `x => x.size` | `$0` is the first argument |

There is no garbage collector: memory is freed by reference counting (ARC). Two objects that hold each other are never
freed, so one of the references is made `weak`.

## SwiftUI

| SwiftUI | React |
|---|---|
| `struct MyView: View` | function component |
| `var body` | what the component returns |
| `@State` | `useState` |
| `@AppStorage` | `useState` saved to `localStorage` |
| `@Binding` | `value` + `onChange` through props |
| `@Observable class` | a store (similar to MobX) |
| `@Environment`, `.environment(x)` | `useContext`, `Provider` |
| `.task { }` | `useEffect` cancelled on unmount |
| `ForEach(items)` with `id` | `items.map` with `key` |
| `.id(x)` | `key`: a new value rebuilds the view |
| `VStack` / `HStack` | flex column / row |
| `.padding().background(...)` | styles, but the order matters |

```swift
struct Counter: View {
    @State private var count = 0

    var body: some View {
        Button("Clicked: \(count)") { count += 1 }
    }
}
```

## Tools

| Swift | .NET / Node |
|---|---|
| `swiftc` | `csc` / `tsc` |
| `DiskManagement.xcodeproj`, `xcodebuild` | `.sln` + `.csproj`, `dotnet build` |
| `.xcconfig` | `Directory.Build.props` |
| Swift Testing: `@Test`, `#expect` | xUnit: `[Fact]`, `Assert` |
| SwiftPM, `Package.swift` | NuGet + `.csproj` / npm + `package.json` (not used here) |
| `.app` | a folder with the program and its resources that Finder shows as a single file |

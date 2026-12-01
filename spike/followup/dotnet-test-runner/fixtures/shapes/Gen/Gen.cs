using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.Diagnostics;
using Microsoft.CodeAnalysis.Text;
using System.Collections.Immutable;
using System.Text;

// A source generator and an analyzer in one assembly (the two project shapes the task names).
[Generator]
public sealed class HelloGenerator : IIncrementalGenerator
{
    public void Initialize(IncrementalGeneratorInitializationContext ctx) =>
        ctx.RegisterPostInitializationOutput(c => c.AddSource("Hello.g.cs",
            SourceText.From("namespace Gen { public static class Hello { public static string Say() => \"generated\"; } }", Encoding.UTF8)));
}

[DiagnosticAnalyzer(Microsoft.CodeAnalysis.LanguageNames.CSharp)]
public sealed class NoTodoAnalyzer : DiagnosticAnalyzer
{
    static readonly DiagnosticDescriptor Rule = new("SPK001", "No TODO type names", "Type '{0}' contains TODO", "Spike",
        DiagnosticSeverity.Warning, true);
    public override ImmutableArray<DiagnosticDescriptor> SupportedDiagnostics => ImmutableArray.Create(Rule);
    public override void Initialize(AnalysisContext c)
    {
        c.ConfigureGeneratedCodeAnalysis(GeneratedCodeAnalysisFlags.None);
        c.EnableConcurrentExecution();
        c.RegisterSymbolAction(x => { if (x.Symbol.Name.Contains("TODO")) x.ReportDiagnostic(Diagnostic.Create(Rule, x.Symbol.Locations[0], x.Symbol.Name)); }, SymbolKind.NamedType);
    }
}

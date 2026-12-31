using Microsoft.Playwright;
using StockTvBlazor.E2ETests.Fixtures;
using StockTvBlazor.E2ETests.Helpers;
using System.Text;
using System.Text.Json;
using Xunit;
using Xunit.Abstractions;

namespace StockTvBlazor.E2ETests.Tests.Phases;

/// <summary>Export und Import der Einstellungen auf /themes, einschliesslich abgelehnter Dateien.</summary>
[Collection("E2E Sequential")]
public class Phase16ThemesTransferE2ETests : PhaseTestBase
{
	private const string ThemeName = "E2E Transfer Theme";

	public Phase16ThemesTransferE2ETests(AppFixture fixture, ITestOutputHelper output)
		: base(fixture, output)
	{
		CurrentPhase = "Phase 16";
	}

	private IPage Page => Fixture.Page ?? throw new InvalidOperationException("Page is null");

	private ILocator TestTheme => Page.Locator(".theme-item", new() { HasTextString = ThemeName });

	private async Task OpenThemesAsync()
	{
		await Page.GotoAsync("http://localhost:5001/themes");
		await Page.WaitForLoadStateAsync(LoadState.NetworkIdle);
		await Task.Delay(500);
	}

	private Task SelectFileAsync(string name, byte[] content) =>
		Page.Locator(".btn-import input[type='file']").SetInputFilesAsync(
			new FilePayload { Name = name, MimeType = "application/json", Buffer = content });

	private async Task<byte[]> ExportAsync()
	{
		var download = await Page.RunAndWaitForDownloadAsync(() => Page.Locator(".btn-export").ClickAsync());
		Assert.Matches(@"^stocktv-themes-\d{4}-\d{2}-\d{2}\.json$", download.SuggestedFilename);
		return await File.ReadAllBytesAsync(await download.PathAsync());
	}

	private async Task ImportAsync(byte[] content)
	{
		await SelectFileAsync("import.json", content);
		await Page.Locator(".btn-apply").ClickAsync();
		await Assertions.Expect(Page.Locator(".transfer-success")).ToBeVisibleAsync();
	}

	private async Task DeleteTestThemesAsync()
	{
		for (var i = await TestTheme.CountAsync() - 1; i >= 0; i--)
		{
			await TestTheme.Nth(i).Locator(".btn-delete").ClickAsync();
			await Task.Delay(200);
		}
	}

	[Fact]
	public async Task Phase16_ExportDeleteImport_RestoresTheme()
	{
		LogPhaseStart(CurrentPhase, "Test 1: Export, Loeschen, Import");
		await OpenThemesAsync();
		var original = await ExportAsync();

		try
		{
			await Page.Locator(".btn-new").ClickAsync();
			await Page.Locator(".field input[type='text']").First.FillAsync(ThemeName);
			await Page.Locator(".btn-save").ClickAsync();
			await Assertions.Expect(TestTheme).ToHaveCountAsync(1);

			var exported = await ExportAsync();
			Log(CurrentPhase, "✓ Datei heruntergeladen", LogSymbol.Check);

			await DeleteTestThemesAsync();
			await Assertions.Expect(TestTheme).ToHaveCountAsync(0);

			await SelectFileAsync("import.json", exported);
			await Assertions.Expect(Page.Locator(".transfer-panel")).ToContainTextAsync("1 neu");
			await Assertions.Expect(TestTheme).ToHaveCountAsync(0); // vor der Bestaetigung aendert sich nichts

			await Page.Locator(".btn-apply").ClickAsync();
			await Assertions.Expect(TestTheme).ToHaveCountAsync(1);
			// Der Editor zeigt das importierte, jetzt aktive Theme.
			await Assertions.Expect(Page.Locator(".field input[type='text']").First).ToHaveValueAsync(ThemeName);
			Log(CurrentPhase, "✓ Theme nach dem Import wieder vorhanden", LogSymbol.Check);

			await Task.Delay(DEBOUNCE_DELAY_MS);
			var config = await Fixture.ReadLocalFileAsync("stocktv.config.json", json => json.Contains(ThemeName));
			using var document = JsonDocument.Parse(config);
			Assert.Contains(document.RootElement.GetProperty("UI").GetProperty("CustomThemes").EnumerateArray(),
				t => t.GetProperty("Name").GetString() == ThemeName);

			LogPhaseEnd(CurrentPhase);
		}
		finally
		{
			await OpenThemesAsync();
			await DeleteTestThemesAsync();
			await ImportAsync(original);
			await Task.Delay(DEBOUNCE_DELAY_MS);
		}
	}

	[Fact]
	public async Task Phase16_InvalidFile_IsRejectedWithoutChanges()
	{
		LogPhaseStart(CurrentPhase, "Test 2: Ungueltige Datei wird abgelehnt");
		await OpenThemesAsync();
		await Task.Delay(DEBOUNCE_DELAY_MS); // das Oeffnen der Seite speichert selbst
		var before = await Fixture.ReadLocalFileAsync("stocktv.config.json");
		var valid = Encoding.UTF8.GetString(await ExportAsync());

		foreach (var (content, expected) in new[]
		{
			("kein json", "kein gültiges JSON"),
			("{}", "keine Exportdatei"),
			(valid.Replace("\"Version\": 1", "\"Version\": 99"), "aktualisieren"),
			(valid.Replace("\"TeamNameWeight\":", "\"TeamNameWeight\": 5, \"Alt\":"), "TeamNameWeight")
		})
		{
			await SelectFileAsync("defekt.json", Encoding.UTF8.GetBytes(content));
			await Assertions.Expect(Page.Locator(".transfer-error")).ToContainTextAsync(expected);
			await Assertions.Expect(Page.Locator(".btn-apply")).ToHaveCountAsync(0);
			Log(CurrentPhase, $"✓ Abgelehnt: {expected}", LogSymbol.Check);
		}

		await Page.Locator(".btn-close-panel").ClickAsync();
		await Assertions.Expect(Page.Locator(".transfer-panel")).ToHaveCountAsync(0);

		await Task.Delay(DEBOUNCE_DELAY_MS);
		Assert.Equal(before, await Fixture.ReadLocalFileAsync("stocktv.config.json"));

		LogPhaseEnd(CurrentPhase);
	}
}

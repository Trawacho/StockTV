using Microsoft.Playwright;
using StockTvBlazor.E2ETests.Fixtures;
using StockTvBlazor.E2ETests.Helpers;
using Xunit;
using Xunit.Abstractions;

namespace StockTvBlazor.E2ETests.Tests.Phases;

/// <summary>
/// Phase 15: Werbeseite. Ohne hochgeladenes Bild erscheint das StockTV-Logo, SetImage zeigt das
/// Bild sofort an, ClearImage loescht es und kehrt zum Spiel zurueck.
/// </summary>
[Collection("E2E Sequential")]
public class Phase15MarketingE2ETests : PhaseTestBase
{
	private const string Logo = ".marketing-logo";
	private const string UploadedImage = ".marketing-image";

	// 1x1-PNG
	private static readonly byte[] TestImage = Convert.FromBase64String(
		"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==");

	public Phase15MarketingE2ETests(AppFixture fixture, ITestOutputHelper output)
		: base(fixture, output)
	{
		CurrentPhase = "Phase 15";
	}

	[Fact]
	public async Task Phase15_Marketing_LogoAndUploadedImage()
	{
		LogPhaseStart("Phase 15", "Werbeseite mit Standardlogo");
		Assert.NotNull(Fixture.Page);

		try
		{
			await ConfigureAndValidateSettings(modus: 0, maxPunkteProKehre: 15, maxKehrenProSpiel: 30);
			SendAndExpectAck("ClearImage");

			await Fixture.Page!.GotoAsync("http://localhost:5001/training");
			await Fixture.Page.WaitForLoadStateAsync(LoadState.NetworkIdle);
			await Task.Delay(1000);

			SendAndExpectAck("GoToImage");
			await ExpectPageAsync("marketing");
			await ExpectLoadedImageAsync(Logo);
			Log(CurrentPhase, "GoToImage ohne Bild zeigt das StockTV-Logo", LogSymbol.Check);

			SendAndExpectAck("GoToImage");
			await Task.Delay(1000);
			await ExpectPageAsync("marketing");
			await ExpectLoadedImageAsync(Logo);
			Log(CurrentPhase, "Erneutes GoToImage ändert nichts", LogSymbol.Check);

			SendAndExpectAck("ClearImage");
			await ExpectPageAsync("training");
			Log(CurrentPhase, "ClearImage führt zurück zum Spiel", LogSymbol.Check);

			SendAndExpectAck("SetImage", TestImage);
			await ExpectPageAsync("marketing");
			await ExpectLoadedImageAsync(UploadedImage);
			Log(CurrentPhase, "SetImage zeigt das hochgeladene Bild sofort an", LogSymbol.Check);

			SendAndExpectAck("ClearImage");
			await ExpectPageAsync("training");

			SendAndExpectAck("GoToImage");
			await ExpectPageAsync("marketing");
			await ExpectLoadedImageAsync(Logo);
			Log(CurrentPhase, "ClearImage löscht das Bild, danach erscheint wieder das Logo", LogSymbol.Check);
		}
		finally
		{
			Fixture.SendNetMqRaw("ClearImage");
			LogPhaseEnd("Phase 15");
		}
	}

	private void SendAndExpectAck(string topic, byte[]? payload = null)
	{
		var response = Fixture.SendNetMqRaw(topic, payload);
		Assert.Equal("ACK", response.Last.ConvertToString());
	}

	private async Task ExpectPageAsync(string page)
	{
		await Assertions.Expect(Fixture.Page!).ToHaveURLAsync($"http://localhost:5001/{page}");

		// Der Server erfaehrt den Seitenwechsel erst, wenn die neue Seite interaktiv ist.
		await Task.Delay(1000);
	}

	private async Task ExpectLoadedImageAsync(string selector)
	{
		await Assertions.Expect(Fixture.Page!.Locator(selector)).ToBeVisibleAsync();
		await Fixture.Page.WaitForFunctionAsync("s => document.querySelector(s)?.naturalWidth > 0", selector);
	}
}

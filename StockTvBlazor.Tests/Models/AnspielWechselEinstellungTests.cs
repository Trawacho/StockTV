using Microsoft.Extensions.Logging.Abstractions;
using StockTvBlazor.Components.ViewModels;
using StockTvBlazor.Models;
using StockTvBlazor.Services;
using StockTvBlazor.Settings;

namespace StockTvBlazor.Tests.Models;

/// <summary>Der Wechsel des Anspiels je Kehre ist auf /themes abschaltbar.</summary>
public class AnspielWechselEinstellungTests
{
	[Theory]
	[InlineData(true, "A", "B »")]
	[InlineData(false, "« A", "B")]
	public async Task Zweite_Kehre(bool wechselJeKehre, string links, string rechts)
	{
		var settingsService = new SettingsService(NullLogger<SettingsService>.Instance, new FileLoggerProvider());
		await settingsService.InitializeAsync();
		var settings = settingsService.CurrentSettings;
		settings.Game.CurrentModus = GameSettings.Modus.Turnier;
		settings.Game.MaxKehrenProSpiel = 6;
		settings.UI.CurrentRichtung = UiSettings.Richtung.Rechts;
		settings.UI.AnspielFrame.WechselJeKehre = wechselJeKehre;
		var matchService = new MatchService(settingsService, NullLogger<MatchService>.Instance, null!, null!); // Netzwerk wird hier nicht gebraucht
		matchService.InitializeMatch();
		matchService.CurrentMatch.ClearBegegnungen();
		matchService.CurrentMatch.Reset(force: true);
		matchService.CurrentMatch.AddBegegnung(new Begegnung(1, "« A", "B"));
		using var vm = new TurnierViewModel(settingsService, matchService);

		matchService.CurrentMatch.AddTurn(Turn.Create(1, UiSettings.Richtung.Rechts, true));

		Assert.Equal((links, rechts), (vm.LeftTeamName, vm.RightTeamName));
	}
}

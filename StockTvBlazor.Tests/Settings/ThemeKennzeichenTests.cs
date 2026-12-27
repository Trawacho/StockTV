using StockTvBlazor.Settings;
using Theme = StockTvBlazor.Settings.UiSettings.Theme;

namespace StockTvBlazor.Tests.Settings;

/// <summary>Je Hell und Dunkel gilt hoechstens ein eigenes Theme.</summary>
public class ThemeKennzeichenTests
{
	private static CustomTheme Custom(string name, Theme? kennzeichen) => new() { Name = name, BaseTheme = kennzeichen };

	[Fact]
	public void ThemeFor_WithoutCustomTheme_IsBuiltIn()
	{
		var ui = new UiSettings();

		Assert.Equal(UiSettings.HellThemeId, ui.ThemeFor(Theme.Hell).Id);
		Assert.Equal(UiSettings.DunkelThemeId, ui.ThemeFor(Theme.Dunkel).Id);
	}

	[Fact]
	public void Toggle_SwitchesOnlyBetweenHellAndDunkel()
	{
		var ui = new UiSettings();
		var hell = Custom("Halle", Theme.Hell);
		var unbenutzt = Custom("Entwurf", null);
		ui.AddOrUpdateCustomTheme(hell);
		ui.AddOrUpdateCustomTheme(unbenutzt);
		ui.ActivateTheme(unbenutzt.Id);

		Assert.Equal(Theme.Hell, ui.ActiveKennzeichen);

		ui.ToggleTheme();
		Assert.Equal(UiSettings.DunkelThemeId, ui.ActiveThemeId);
		Assert.Equal(Theme.Dunkel, ui.ActiveKennzeichen);

		ui.ToggleTheme();
		Assert.Equal(hell.Id, ui.ActiveThemeId);
		Assert.Equal(Theme.Hell, ui.ActiveKennzeichen);
	}

	[Fact]
	public void AddOrUpdate_TakesMarkFromOtherTheme()
	{
		var ui = new UiSettings();
		var alt = Custom("Alt", Theme.Dunkel);
		var neu = Custom("Neu", Theme.Dunkel);
		ui.AddOrUpdateCustomTheme(alt);
		ui.ActivateTheme(alt.Id);

		ui.AddOrUpdateCustomTheme(neu);

		Assert.Null(alt.BaseTheme);
		Assert.Equal(neu.Id, ui.ThemeFor(Theme.Dunkel).Id);
		Assert.Equal(neu.Id, ui.ActiveThemeId); // Dunkel war aktiv und bleibt es
	}

	[Fact]
	public void AddOrUpdate_SameObjectChangedInPlace_KeepsDunkelActive()
	{
		var ui = new UiSettings();
		var entwurf = Custom("Entwurf", null);
		var nacht = Custom("Nacht", Theme.Dunkel);
		ui.AddOrUpdateCustomTheme(entwurf);
		ui.AddOrUpdateCustomTheme(nacht);
		ui.ActivateTheme(nacht.Id);

		entwurf.BaseTheme = Theme.Dunkel; // /themes aendert das Objekt, das schon in der Liste steht
		ui.AddOrUpdateCustomTheme(entwurf);

		Assert.Equal(entwurf.Id, ui.ActiveThemeId);
		Assert.Null(nacht.BaseTheme);
	}

	[Fact]
	public void ActiveTheme_WithoutStoredChoice_IsOwnHellTheme()
	{
		var hell = Custom("Halle", Theme.Hell);
		var ui = new UiSettings { CustomThemes = [hell] };

		Assert.Equal(hell.Id, ui.ActiveTheme.Id);
	}

	[Fact]
	public void Remove_ActiveDunkelTheme_FallsBackToBuiltInDunkel()
	{
		var ui = new UiSettings();
		var dunkel = Custom("Nacht", Theme.Dunkel);
		ui.AddOrUpdateCustomTheme(dunkel);
		ui.ActivateTheme(dunkel.Id);

		ui.RemoveCustomTheme(dunkel.Id);

		Assert.Equal(UiSettings.DunkelThemeId, ui.ActiveThemeId);
	}

	[Fact]
	public void EnsureUniqueThemeMarks_KeepsActiveTheme()
	{
		var erstes = Custom("Erstes", Theme.Hell);
		var aktives = Custom("Aktives", Theme.Hell);
		var ui = new UiSettings { CustomThemes = [erstes, aktives], ActiveThemeId = aktives.Id };

		Assert.True(ui.EnsureUniqueThemeMarks());

		Assert.Null(erstes.BaseTheme);
		Assert.Equal(Theme.Hell, aktives.BaseTheme);
		Assert.False(ui.EnsureUniqueThemeMarks());
	}
}

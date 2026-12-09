--!strict
-- Visual language for the interface: warm cream panels, thick plum outlines, saturated yarn
-- accents and a rounded display font. Everything reads like a cosy craft box.

local Theme = {}

Theme.font = Enum.Font.FredokaOne
Theme.bodyFont = Enum.Font.GothamMedium
Theme.boldFont = Enum.Font.GothamBold

Theme.colors = {
	cream = Color3.fromHex("#FFF6EE"),
	paper = Color3.fromHex("#FBE9DA"),
	ink = Color3.fromHex("#4A2C40"),
	inkSoft = Color3.fromHex("#7A5A6E"),
	pink = Color3.fromHex("#E85D75"),
	pinkDark = Color3.fromHex("#B8405A"),
	yellow = Color3.fromHex("#F2C14E"),
	yellowDark = Color3.fromHex("#C9952A"),
	green = Color3.fromHex("#6CC97A"),
	greenDark = Color3.fromHex("#3F9A50"),
	blue = Color3.fromHex("#5AB0F5"),
	blueDark = Color3.fromHex("#327FC2"),
	purple = Color3.fromHex("#B57BFF"),
	purpleDark = Color3.fromHex("#8350CF"),
	grey = Color3.fromHex("#C9BFB5"),
	greyDark = Color3.fromHex("#9A8F86"),
	white = Color3.new(1, 1, 1),
	shadow = Color3.fromHex("#2B1626"),
	gold = Color3.fromHex("#FFD36B"),
}

Theme.radius = UDim.new(0, 14)
Theme.stroke = 3

-- Button palettes: { fill, darker edge }
Theme.buttons = {
	pink = { Theme.colors.pink, Theme.colors.pinkDark },
	green = { Theme.colors.green, Theme.colors.greenDark },
	yellow = { Theme.colors.yellow, Theme.colors.yellowDark },
	blue = { Theme.colors.blue, Theme.colors.blueDark },
	purple = { Theme.colors.purple, Theme.colors.purpleDark },
	grey = { Theme.colors.grey, Theme.colors.greyDark },
	cream = { Theme.colors.cream, Theme.colors.paper },
}

return Theme

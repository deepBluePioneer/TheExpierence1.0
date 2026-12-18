--!strict
--[[
	LevelAssets: the package asset id of every template LevelBuilder uses,
	by set (the folder names in the Assets place and in
	ReplicatedStorage.Assets). LevelService loads the latest version of each
	when the server starts.

	A new template: publish it from the Assets place (/asset-normalize), add
	its id here, and insert its package into ReplicatedStorage.Assets.<Set> of
	each Chapter place (the fallback and the Studio preview).
]]

return table.freeze({
	MuseumProps = table.freeze({
		Bust_Greek = 99877088763742,
		Bust_Marble = 70497941759930,
		Column_Round = 135285345294777,
		Frame_Fancy = 121631286153676,
		Frame_Hanging = 133685125940007,
		Frame_Standing = 88652029082091,
		Head_Bull = 85312973458619,
		Head_Horse = 140689402656132,
		Relic_Bell = 110724783845807,
		Relic_Chalice = 126220345849213,
		Statue_Aphrodite = 78299163485643,
		Statue_BronzeRay = 121537390905906,
		Statue_BronzeShark = 92460820510220,
		Statue_BronzeWhale = 138581000081067,
		Statue_Cat = 135147429324069,
		Statue_FoxLow = 73405489230682,
		Statue_HorseLow = 123346716725727,
		Statue_ParthenonScan = 83997156259773,
		Statue_RomanticWealth = 100272845241477,
		Statue_StagLow = 104960185024887,
		Statue_WoodenElephant = 94134238473069,
		Vase_Ancient = 107631527818134,
		Vase_Brass02 = 133291257907911,
		Vase_Brass03 = 76073578515533,
		Vase_Ceramic = 75647674042192,
		Vase_Chinese = 91636471398710,
		Vase_Tall = 76042283985765,
	}),
	NaturalHistory = table.freeze({ -- Hall of Fossils (assets/models/fossils/CREDITS.md)
		Fossil_Archaeopteryx = 96410931428766,
		Fossil_IrishDeer = 125569370926539,
		Fossil_LowpolySet = 119243349898110,
		Fossil_Seashell = 116165307665049,
		Meteorite_Set = 118075894413391,
		Meteorite_VacaMuerta = 72591418469430,
		Skeleton_Mammoth = 86336080029243,
		Skeleton_TRex = 94386677510531,
		Skeleton_Triceratops = 123500049082133,
		Skull_Dinosaur = 109147962127201,
		Skull_Lion = 129630621536482,
		Skull_Spoonbill = 137355293152893,
		Skull_Tiger = 88104547168705,
	}),
	LevelObjects = table.freeze({
		CeilingLamp = 132139604137911,
		Chandelier_Atrium = 81483484623645,
		Chandelier_Hall = 133806730076892,
		ClipLamp = 84678882358825,
		Crate = 105816518678989,
		CuratorDesk = 108377743166379,
		DoorButton = 95209054964311,
		Door_Lift = 135793385331007,
		Door_Slide = 118096808691597,
		DroneDock = 127006702723312,
		Elevator = 104110891996448,
		GalleryBench = 111224062212535,
		GoldBar = 84061768502944,
		HidingSpot_Cabinet = 110274967673135,
		HidingSpot_Crawlspace = 113954545971916,
		LobbyBench = 85770741423056,
		LobbyIsland = 108490647424034,
		OfficeDesk = 120907145763644,
		Painting_Landscape = 101070585021576,
		Painting_Portrait = 71435479961551,
		Plaque = 91323443945008,
		SecurityCamera = 112302557321312,
		WarehouseShelf = 106046388232307,
		WarehouseYard = 105711133258754,
	}),
}) :: { [string]: { [string]: number } }

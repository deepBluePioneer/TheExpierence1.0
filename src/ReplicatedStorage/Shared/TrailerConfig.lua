--!strict
--[[
	Trailer defaults (frozen). The trailer is a dev-only recording tool
	(TrailerService / TrailerController), Studio only, never part of normal play.

	Shots: folders inside the place's trailer folder (tagged Tags.Trailer).
	Each shot holds CutsceneService Helper points: parts named 1, 2, 3...
	whose CFrames are the camera's stops. Optional attributes on a shot folder:
	  Order       number  where it falls in the trailer (default: by name)
	  Duration    number  seconds (default ShotDuration)
	  Easing      string  "Linear", "InOutSine", "OutQuad"... (default ShotEasing)
	  FovStart    number  field of view at the start (default Fov)
	  FovEnd      number  ...and at the end (default: FovStart)
	  Transition  string  "Cut" or "Fade": how this shot comes in (default Cut)
	  FadeTime    number  seconds of black for a Fade (default FadeTime)
	  Skip        boolean leave it out of Play all
	  Anchor      string  "Tag:Room" of an object the shot is framed on, and
	  AnchorAt    CFrame  where it was then: the shot moves with the live object
	  Cue1, Cue2  string  timed actions, e.g. "1.5 Door HallEast open",
	                      "4 Lights GreatHall on", "0 Spider Spider",
	                      "0.6 Lightning 1" (TrailerService lists them)

	Studio only: TrailerService removes the shots on live servers.
]]
return table.freeze({
	Enabled = false, -- master switch: false turns the trailer off everywhere, Studio included
	StudioOnly = true, -- live servers remove the trailer folders and never run it

	ShotDuration = 6,
	ShotEasing = "InOutSine",
	Fov = 60,
	FadeTime = 0.8,

	LightningLinger = 3.5, -- the trailer's lightning flashes hold this many times longer than in play
	Countdown = 3, -- seconds of black before the first shot (start your recorder)
	EndHold = 1, -- seconds of black after the last shot
	Speed = 1, -- playback speed (0.5 = half speed)
	Letterbox = true, -- cinematic bars
	LetterboxRatio = 2.39, -- width / height of the picture between the bars
	HideCharacter = true, -- your own avatar out of shot
	Loop = false,
})

local dkjson = require"dkjson"
local Pretty = require"Moonrise.Tools.Pretty"
local Heartstrings = require"Moonrise.Heartstrings"
local Stream = require"Moonrise.Stream"

---@param BeetsDatabasePath string
---@param MPDDatabasePath string
local function Main(Prefix, BeetsDatabasePath, MPDDatabasePath, OutputDatabasePath)
	local sqliteIO = {
		In = Heartstrings.Pipe();
		Out = Heartstrings.Pipe();
		Error = Heartstrings.Pipe();
	}
	local sqliteProcess = Heartstrings.Process(
		"sqlite3", {
			Arguments = {
				BeetsDatabasePath;
				[[-json]], [[select * from items;]];
			};
			IO = sqliteIO;
		}, function()
		end
	)
	local BufferedOut = Stream.Buffered(sqliteIO.Out)
	local Output = ""
	local Chunk, Error, Events = "", nil, nil
	local Chunks = {}
	repeat
		table.insert(Chunks, Chunk)
		Chunk, Error, Events = sqliteIO.Out:Read(1024*4)
	until Chunk == "" or Error
	Output = table.concat(Chunks)
	local BeetsDatabase = dkjson.decode(Output)
	--table.sort(BeetsDatabase, function(LHS, RHS) return LHS.path < RHS.path end)
	local Songs  = {}
	for _, Song in ipairs(BeetsDatabase) do
		Song.path = Song.path:gsub("^".. Prefix, "")
		Songs[Song.path] = Song
		print("beets song", Song.path)
	end
	local MPDDatabase = io.open(MPDDatabasePath, "r")
	assert(MPDDatabase)
	local OutputDatabase = io.open(OutputDatabasePath, "w")
	assert(OutputDatabase)
	local InfoMode = false
	local Info = {
		tags = {};
	}
	local DirectoryStack = {}
	local CurrentSongPath = ""
	local WroteAlbumArtist = false
	local WroteAlbumTitle = false
	local WroteAlbumDate = false
	local CurrentSongBeetsData
	for Line in MPDDatabase:lines() do
		if Line == "info_begin" then
			OutputDatabase:write"info_begin\n"
			InfoMode = true
		elseif Line == "info_end" then
			OutputDatabase:write"info_end\n"
			InfoMode = false
		elseif Line == "song_end" then
			if not WroteAlbumArtist then
				if CurrentSongBeetsData and CurrentSongBeetsData.albumartist then
					print("Adding AlbumArtist", CurrentSongBeetsData.albumartist)
					OutputDatabase:write(
						("AlbumArtist: %s\n"):format(CurrentSongBeetsData.albumartist)
					)
				end
			end
			if not WroteAlbumTitle then
				if CurrentSongBeetsData and CurrentSongBeetsData.album then
					print("Adding Album", CurrentSongBeetsData.album)
					OutputDatabase:write(
						("Album: %s\n"):format(CurrentSongBeetsData.album)
					)
				end
			end
			if not WroteAlbumDate then
				if CurrentSongBeetsData and CurrentSongBeetsData.year then
					print("Adding Date", CurrentSongBeetsData.year .."-".. CurrentSongBeetsData.month .."-".. CurrentSongBeetsData.day)
					OutputDatabase:write(
						("Date: %s\n"):format(CurrentSongBeetsData.year .."-".. CurrentSongBeetsData.month .."-".. CurrentSongBeetsData.day)
					)
				end
			end
			OutputDatabase:write"song_end\n"
			CurrentSongPath = ""
			CurrentSongBeetsData = nil
		elseif Line == "playlist_end" then
			OutputDatabase:write"playlist_end\n"
		else
			local Key, Value = Line:match"([^:]+): (.+)"
			if InfoMode then
				if Key == "tag" then
					table.insert(Info.tags, Value)
				else
					Info[Key] = Value
				end
			else
				if Key == "begin" then
					table.insert(DirectoryStack, Value)
				elseif Key == "end" then
					table.remove(DirectoryStack, #DirectoryStack)
				elseif Key == "song_begin" then
					WroteAlbumArtist = false
					WroteAlbumTitle = false
					WroteAlbumDate = false
					CurrentSongPath = DirectoryStack[#DirectoryStack] .."/".. Value
					CurrentSongBeetsData = Songs[CurrentSongPath]
					print("MPD song", CurrentSongPath)
				else
					if CurrentSongBeetsData then
						local Replace = Value
						if Key == "Artist" then
							Replace = CurrentSongBeetsData.artist
						elseif Key == "AlbumArtist" then
							Replace = CurrentSongBeetsData.albumartist
						elseif Key == "Album" then
							Replace = CurrentSongBeetsData.album
						elseif Key == "Title" then
							Replace = CurrentSongBeetsData.title
						elseif Key == "Date" then
							Replace = CurrentSongBeetsData.year .."-".. CurrentSongBeetsData.month .."-".. CurrentSongBeetsData.day
						end
						if (Value ~= Replace) then
							print(Key, Value, "->", Replace)
						end
						Value = Replace or Value
					end
				end
			end
			if Key == "AlbumArtist" then
				WroteAlbumArtist = true
			end
			if Key == "Album" then
				WroteAlbumTitle = true
			end
			if Key == "Date" then
				WroteAlbumDate = true
			end
			OutputDatabase:write(
				("%s: %s\n"):format(Key, Value)
			)
		end
	end
	return true
end

return Main

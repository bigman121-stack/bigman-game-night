-- Trivia Showdown question bank. Every question is original, general-knowledge only.
-- Shape of each entry: { q = string, choices = {4 strings}, answer = 1..4, category = id }
-- The server shuffles the choice order per match (M.Pick), so the answer index
-- stored here is only the "authoring" order.

local M = {}

M.Categories = {
	{ id = "science", name = "Science", icon = "🔬", color = Color3.fromRGB(46, 204, 113) },
	{ id = "geography", name = "Geography", icon = "🌍", color = Color3.fromRGB(52, 152, 219) },
	{ id = "music", name = "Music", icon = "🎵", color = Color3.fromRGB(155, 89, 182) },
	{ id = "movies", name = "Movies & Shows", icon = "🎬", color = Color3.fromRGB(231, 76, 60) },
	{ id = "food", name = "Food & Drink", icon = "🍕", color = Color3.fromRGB(230, 126, 34) },
	{ id = "space", name = "Space", icon = "🚀", color = Color3.fromRGB(99, 102, 241) },
	{ id = "history", name = "History", icon = "🏛️", color = Color3.fromRGB(202, 138, 4) },
	{ id = "sport", name = "Sport", icon = "⚽", color = Color3.fromRGB(20, 184, 166) },
}

function M.GetCategory(id)
	for _, c in ipairs(M.Categories) do
		if c.id == id then
			return c
		end
	end
	return M.Categories[1]
end

M.List = {}

local function Q(category, q, a, b, c, d, answer)
	table.insert(M.List, { q = q, choices = { a, b, c, d }, answer = answer, category = category })
end

-- Science -------------------------------------------------------------------
Q("science", "Which gas do plants take in from the air to make food?", "Oxygen", "Carbon dioxide", "Nitrogen", "Helium", 2)
Q("science", "What is the chemical symbol for gold?", "Ag", "Gd", "Au", "Go", 3)
Q("science", "About how many bones does an adult human have?", "106", "156", "206", "306", 3)
Q("science", "What is the hardest natural substance on Earth?", "Quartz", "Iron", "Granite", "Diamond", 4)
Q("science", "At sea level, water boils at how many degrees Celsius?", "90", "100", "110", "120", 2)
Q("science", "Which organ pumps blood around the body?", "Lungs", "Liver", "Heart", "Kidney", 3)
Q("science", "Which force pulls objects toward the ground?", "Gravity", "Friction", "Magnetism", "Inertia", 1)
Q("science", "What is the chemical formula for water?", "HO2", "H2O", "H2O2", "OH", 2)
Q("science", "What do bees collect from flowers to make honey?", "Resin", "Dew", "Seeds", "Nectar", 4)
Q("science", "Which is the lightest chemical element?", "Helium", "Hydrogen", "Lithium", "Carbon", 2)
Q("science", "Which travels faster through the air?", "Sound", "Light", "A strong wind", "Thunder", 2)
Q("science", "What kind of animal is a dolphin?", "Fish", "Reptile", "Mammal", "Amphibian", 3)
Q("science", "What is the centre of an atom called?", "Shell", "Cell", "Orbit", "Nucleus", 4)
Q("science", "Which blood cells carry oxygen around the body?", "Red blood cells", "White blood cells", "Platelets", "Plasma", 1)
Q("science", "Which unit measures electric current?", "Volt", "Watt", "Ampere", "Ohm", 3)

-- Geography -----------------------------------------------------------------
Q("geography", "Which river is the longest in Africa?", "Congo", "Niger", "Zambezi", "Nile", 4)
Q("geography", "What is the capital city of Australia?", "Sydney", "Melbourne", "Canberra", "Perth", 3)
Q("geography", "Which is the largest ocean on Earth?", "Atlantic", "Pacific", "Indian", "Arctic", 2)
Q("geography", "On which continent is Egypt mostly located?", "Asia", "Europe", "South America", "Africa", 4)
Q("geography", "What is the capital city of Japan?", "Tokyo", "Kyoto", "Osaka", "Nagoya", 1)
Q("geography", "Which mountain is the highest above sea level?", "K2", "Mount Everest", "Kilimanjaro", "Denali", 2)
Q("geography", "Which country has the largest land area?", "Canada", "China", "Russia", "Australia", 3)
Q("geography", "Which is the world's largest hot desert?", "Gobi", "Kalahari", "Mojave", "Sahara", 4)
Q("geography", "What is the capital city of Canada?", "Ottawa", "Toronto", "Vancouver", "Montreal", 1)
Q("geography", "Which European country is shaped like a boot?", "Spain", "Greece", "Italy", "Portugal", 3)
Q("geography", "Which river flows through the city of London?", "Seine", "Thames", "Danube", "Rhine", 2)
Q("geography", "How many continents are there?", "5", "6", "8", "7", 4)
Q("geography", "Which is the smallest continent by land area?", "Europe", "Antarctica", "Australia", "Africa", 3)
Q("geography", "What is the capital city of Brazil?", "Rio de Janeiro", "Brasilia", "Sao Paulo", "Salvador", 2)
Q("geography", "Which sea lies between southern Europe and North Africa?", "Baltic Sea", "Red Sea", "Caspian Sea", "Mediterranean Sea", 4)

-- Music ---------------------------------------------------------------------
Q("music", "How many strings does a standard guitar have?", "4", "5", "6", "7", 3)
Q("music", "Which instrument has black and white keys?", "Piano", "Drum", "Flute", "Trumpet", 1)
Q("music", "Which composer wrote the set of concertos called The Four Seasons?", "Mozart", "Vivaldi", "Bach", "Haydn", 2)
Q("music", "Which instrument family does the violin belong to?", "Brass", "Woodwind", "Percussion", "Strings", 4)
Q("music", "In music, what does the word forte mean?", "Soft", "Loud", "Fast", "Slow", 2)
Q("music", "How many lines are there on a standard musical staff?", "4", "6", "5", "7", 3)
Q("music", "Which of these instruments is made of brass?", "Trumpet", "Clarinet", "Cello", "Harp", 1)
Q("music", "Which composer wrote the Ninth Symphony that ends with Ode to Joy?", "Bach", "Brahms", "Chopin", "Beethoven", 4)
Q("music", "Which brass instrument has a long slide you push back and forth?", "Flute", "Oboe", "Trombone", "Clarinet", 3)
Q("music", "What is a group of four performers called?", "Trio", "Quartet", "Quintet", "Duet", 2)
Q("music", "What is the lowest of the main male singing voices?", "Tenor", "Alto", "Soprano", "Bass", 4)
Q("music", "Which of these is a percussion instrument?", "Violin", "Flute", "Xylophone", "Harp", 3)
Q("music", "As a music direction, what does piano mean?", "Softly", "Loudly", "Quickly", "Slowly", 1)
Q("music", "Which child prodigy born in Salzburg in 1756 wrote over 600 works?", "Haydn", "Mozart", "Schubert", "Handel", 2)
Q("music", "Which silver wind instrument is played by blowing across a hole?", "Oboe", "Tuba", "Flute", "Bassoon", 3)

-- Movies & shows (generic film-making knowledge) ------------------------------
Q("movies", "What is the person who guides the actors and the creative vision of a film called?", "Director", "Editor", "Producer", "Narrator", 1)
Q("movies", "What is the written text of a film, with dialogue and scenes, called?", "Anthem", "Screenplay", "Brochure", "Manifesto", 2)
Q("movies", "Which kind of film is made by moving drawings or models frame by frame?", "Documentary", "Western", "Animation", "Thriller", 3)
Q("movies", "Which famous gold statuette is awarded for achievement in film?", "Grammy", "Tony", "Emmy", "Oscar", 4)
Q("movies", "What is a clapperboard used for on a film set?", "Matching sound to picture", "Making costumes", "Lighting the stage", "Painting scenery", 1)
Q("movies", "Which country is home to the film industry nicknamed Bollywood?", "Brazil", "India", "Egypt", "Mexico", 2)
Q("movies", "What is a short preview clip advertising a film called?", "Prologue", "Epilogue", "Trailer", "Sequel", 3)
Q("movies", "Which film genre is built around songs and dance numbers?", "Musical", "Horror", "Documentary", "Western", 1)
Q("movies", "Who performs dangerous action scenes in place of the lead actors?", "Extras", "Stunt performers", "Editors", "Critics", 2)
Q("movies", "What do we call early films that had no recorded speech?", "Silent films", "Radio plays", "Talkies", "Cartoons", 1)
Q("movies", "Which city is home to the famous Hollywood sign?", "New York", "Chicago", "Miami", "Los Angeles", 4)
Q("movies", "What does CGI stand for in film?", "Camera Grip Index", "Cinema Group Income", "Computer-generated imagery", "Color Gradient Input", 3)
Q("movies", "What is a film that continues the story of an earlier film called?", "Sequel", "Remake", "Trailer", "Spoof", 1)
Q("movies", "What is usually worn to watch a 3D film?", "Hats", "Gloves", "Headphones", "Special glasses", 4)
Q("movies", "What is the list of everyone who worked on a film, shown at the end, called?", "Overture", "Credits", "Preview", "Epilogue", 2)

-- Food & drink --------------------------------------------------------------
Q("food", "Which fruit is the main ingredient of guacamole?", "Mango", "Avocado", "Pear", "Banana", 2)
Q("food", "Which country is pizza traditionally from?", "France", "Spain", "Greece", "Italy", 4)
Q("food", "What grain is sushi traditionally made with?", "Rice", "Wheat", "Oats", "Barley", 1)
Q("food", "Which nut is the main ingredient of marzipan?", "Peanut", "Walnut", "Almond", "Cashew", 3)
Q("food", "What is the main ingredient of bread dough?", "Sugar", "Flour", "Butter", "Rice", 2)
Q("food", "Which vegetable is famous for making people cry when it is chopped?", "Carrot", "Potato", "Celery", "Onion", 4)
Q("food", "Tofu is made from which bean?", "Soybeans", "Kidney beans", "Black beans", "Coffee beans", 1)
Q("food", "Which expensive spice comes from the crocus flower?", "Paprika", "Saffron", "Cinnamon", "Pepper", 2)
Q("food", "Which fruit is dried to make raisins?", "Plums", "Cherries", "Grapes", "Apricots", 3)
Q("food", "Which sweet food do bees make?", "Syrup", "Caramel", "Jam", "Honey", 4)
Q("food", "Which country's bakeries are most famous for the croissant?", "France", "Germany", "Poland", "Norway", 1)
Q("food", "Which legume is the main ingredient of hummus?", "Lentils", "Chickpeas", "Peas", "Peanuts", 2)
Q("food", "Which fruit has its seeds on the outside of its skin?", "Cherry", "Grape", "Strawberry", "Plum", 3)
Q("food", "Which dairy product is made by churning cream?", "Cheese", "Yogurt", "Milk", "Butter", 4)
Q("food", "Which pasta is long, thin and shaped like strings?", "Spaghetti", "Penne", "Macaroni", "Shells", 1)

-- Space ---------------------------------------------------------------------
Q("space", "Which star is closest to Earth?", "Sirius", "The Sun", "Polaris", "Betelgeuse", 2)
Q("space", "Which planet is the largest in our solar system?", "Saturn", "Neptune", "Jupiter", "Earth", 3)
Q("space", "Which planet is known as the Red Planet?", "Venus", "Mercury", "Jupiter", "Mars", 4)
Q("space", "What is the name of Earth's natural satellite?", "The Moon", "Phobos", "Titan", "Europa", 1)
Q("space", "Which planet is famous for its bright rings?", "Mars", "Saturn", "Mercury", "Venus", 2)
Q("space", "How many planets are in our solar system?", "7", "9", "8", "10", 3)
Q("space", "Who was the first human to travel into space, in 1961?", "Neil Armstrong", "Buzz Aldrin", "John Glenn", "Yuri Gagarin", 4)
Q("space", "What is the name of the galaxy that contains our solar system?", "Milky Way", "Andromeda", "Whirlpool", "Sombrero", 1)
Q("space", "Which planet is closest to the Sun?", "Venus", "Mercury", "Mars", "Earth", 2)
Q("space", "What is a space rock called when it burns up as a streak of light in our sky?", "Comet", "Asteroid", "Meteor", "Planet", 3)
Q("space", "Who was the first person to walk on the Moon?", "Buzz Aldrin", "Yuri Gagarin", "Alan Shepard", "Neil Armstrong", 4)
Q("space", "Which planet spins tipped over on its side?", "Uranus", "Mars", "Jupiter", "Mercury", 1)
Q("space", "What is a region of space where gravity is so strong that light cannot escape?", "Nebula", "Black hole", "Comet", "Pulsar", 2)
Q("space", "About how many days does Earth take to orbit the Sun?", "30", "100", "365", "720", 3)
Q("space", "Which planet is the hottest in our solar system?", "Mercury", "Mars", "Jupiter", "Venus", 4)

-- History -------------------------------------------------------------------
Q("history", "Which ancient people built the great pyramids at Giza?", "Egyptians", "Romans", "Vikings", "Aztecs", 1)
Q("history", "In which year did the Second World War end?", "1918", "1945", "1939", "1963", 2)
Q("history", "Who was the first president of the United States?", "Abraham Lincoln", "Thomas Jefferson", "George Washington", "John Adams", 3)
Q("history", "In which country is the Great Wall located?", "Japan", "India", "Mongolia", "China", 4)
Q("history", "From which city was the ancient empire of the Caesars ruled?", "Rome", "Athens", "Cairo", "Babylon", 1)
Q("history", "In which year did the ship Titanic sink?", "1892", "1912", "1925", "1936", 2)
Q("history", "Which explorer sailed across the Atlantic in 1492?", "Marco Polo", "Ferdinand Magellan", "Christopher Columbus", "James Cook", 3)
Q("history", "In which year did the Berlin Wall come down?", "1961", "1975", "1981", "1989", 4)
Q("history", "Which ancient people built the mountain city of Machu Picchu?", "Inca", "Maya", "Aztec", "Olmec", 1)
Q("history", "Who introduced the movable-type printing press to Europe around 1450?", "Leonardo da Vinci", "Johannes Gutenberg", "Galileo Galilei", "Isaac Newton", 2)
Q("history", "Which British queen reigned for 63 years until 1901?", "Elizabeth I", "Mary I", "Victoria", "Anne", 3)
Q("history", "Which ancient Greek city-state was famous for its tough warriors?", "Athens", "Corinth", "Delphi", "Sparta", 4)
Q("history", "Which people sailed from Scandinavia in longships?", "Vikings", "Mongols", "Samurai", "Spartans", 1)
Q("history", "Which brothers made the first powered aeroplane flight in 1903?", "Montgolfier brothers", "Wright brothers", "Lumiere brothers", "Grimm brothers", 2)
Q("history", "Whose almost untouched tomb was discovered in Egypt in 1922?", "Ramses II", "Cleopatra", "Tutankhamun", "Khufu", 3)

-- Sport ---------------------------------------------------------------------
Q("sport", "How many players does a football (soccer) team have on the pitch?", "9", "10", "12", "11", 4)
Q("sport", "In tennis, what is a score of zero called?", "Love", "Nil", "Duck", "Zip", 1)
Q("sport", "At which tournament do players traditionally wear white and play on grass in London?", "Wimbledon", "Roland Garros", "Flushing", "Melbourne Park", 1)
Q("sport", "How many rings are on the Olympic flag?", "4", "5", "6", "7", 2)
Q("sport", "Which sport is played with a shuttlecock?", "Squash", "Table tennis", "Badminton", "Golf", 3)
Q("sport", "How many points is a basketball shot from behind the arc worth?", "1", "2", "4", "3", 4)
Q("sport", "About how far is a full marathon?", "42 kilometres", "21 kilometres", "10 kilometres", "100 kilometres", 1)
Q("sport", "In golf, what is it called when you sink the ball with your first shot on a hole?", "Birdie", "Hole in one", "Eagle", "Bogey", 2)
Q("sport", "How many players from one team are on a volleyball court at a time?", "5", "7", "6", "8", 3)
Q("sport", "In which sport do players score by slam dunking?", "Netball", "Handball", "Rugby", "Basketball", 4)
Q("sport", "How often are the Summer Olympic Games normally held?", "Every 4 years", "Every 2 years", "Every 3 years", "Every 5 years", 1)
Q("sport", "Which sport is played on ice with sticks and a puck?", "Curling", "Ice hockey", "Bandy", "Skating", 2)
Q("sport", "How many stumps make up a cricket wicket?", "2", "4", "3", "5", 3)
Q("sport", "Which martial art's name means the gentle way?", "Karate", "Taekwondo", "Kendo", "Judo", 4)
Q("sport", "In swimming, which stroke is swum on your back?", "Backstroke", "Butterfly", "Breaststroke", "Freestyle", 1)

-- Pick `count` questions for a match: shuffled, balanced across categories,
-- with the four choices re-ordered so the right answer is not predictable.
local function shuffledCopy(q, rng)
	local order = { 1, 2, 3, 4 }
	for i = 4, 2, -1 do
		local j = rng:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	local choices = {}
	local answer = 1
	for k = 1, 4 do
		choices[k] = q.choices[order[k]]
		if order[k] == q.answer then
			answer = k
		end
	end
	return { q = q.q, choices = choices, answer = answer, category = q.category }
end

function M.Pick(rng, count)
	local pool = table.clone(M.List)
	for i = #pool, 2, -1 do
		local j = rng:NextInteger(1, i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	local perCat = {}
	local used = {}
	local out = {}
	local cap = math.ceil(count / #M.Categories) + 1
	for idx, q in ipairs(pool) do
		if #out >= count then
			break
		end
		local c = perCat[q.category] or 0
		if c < cap then
			perCat[q.category] = c + 1
			used[idx] = true
			table.insert(out, shuffledCopy(q, rng))
		end
	end
	for idx, q in ipairs(pool) do
		if #out >= count then
			break
		end
		if not used[idx] then
			table.insert(out, shuffledCopy(q, rng))
		end
	end
	return out
end

return M

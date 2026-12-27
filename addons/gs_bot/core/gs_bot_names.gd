class_name GSBotNames
extends RefCounted

## Names for bots that read like the names people pick, and never "Bot 2" or "Stand-in 3".
##
## [b]Why a pool, and why in the addon.[/b] Every game named its bots its own way: one counted
## them ("Stand-in 2"), one used a list of twelve, one prefixed "Bot". A scoreboard of numbered
## stand-ins tells a player they are alone; a scoreboard of names is a match. The scoreboard
## still marks a bot as a bot where a game wants it to (that is the game's row, not the name).
##
## [b]Deterministic and never doubled.[/b] [method pick] takes the names already in use and a
## salt (the bot's id), and walks the pool from a hashed start, so the same server gives the
## same bot the same name and two bots never share one. A number is appended only on a server with
## more bots than there are names.

# No log channel: a list and a pick.

const POOL := [
	"Ash", "Basil", "Birch", "Blaze", "Bramble", "Cinder", "Clover", "Comet", "Copper", "Cricket",
	"Dune", "Ember", "Fable", "Fern", "Flint", "Frost", "Gale", "Garnet", "Glimmer", "Gravel",
	"Hazel", "Hollow", "Indigo", "Ivy", "Jasper", "Juniper", "Kestrel", "Lark", "Loam", "Maple",
	"Marlin", "Moss", "Nettle", "Nova", "Onyx", "Orbit", "Pebble", "Pike", "Quartz", "Quill",
	"Raven", "Reed", "Ripple", "Rook", "Rowan", "Rust", "Saffron", "Sable", "Sage", "Slate",
	"Sorrel", "Spark", "Sprocket", "Tansy", "Thistle", "Tinder", "Topaz", "Vale", "Vesper", "Wren",
	"Yarrow", "Zephyr", "Aaron", "Abby", "Adam", "Ada", "Aiden", "Alan", "Alec", "Alice", "Alina",
	"Amber", "Amir", "Ana", "Andy", "Angel", "Anna", "Anton", "Archie", "Ariel", "Arlo", "Asher",
	"Astrid", "Axel", "Barney", "Bart", "Beau", "Becca", "Benji", "Bill", "Blair", "Bo", "Bobby",
	"Boris", "Brad", "Brent", "Brian", "Brianna", "Brooke", "Bruce", "Bryce", "Caleb", "Callum",
	"Camila", "Carl", "Carmen", "Cass", "Cedric", "Chad", "Chase", "Chester", "Chris", "Cindy",
	"Clark", "Claude", "Cliff", "Cody", "Cole", "Connor", "Cooper", "Corey", "Curtis", "Cyrus",
	"Dakota", "Dale", "Damian", "Dana", "Daniel", "Daphne", "Darcy", "Dave", "Dawson", "Declan",
	"Dennis", "Derek", "Devin", "Dexter", "Diego", "Dina", "Dmitri", "Donnie", "Dora", "Drake",
	"Duke", "Duncan", "Dylan", "Eddie", "Edgar", "Eli", "Elias", "Ella", "Ellie", "Elmer", "Emery",
	"Emil", "Emma", "Enzo", "Erin", "Ernie", "Ethan", "Evan", "Eve", "Faith", "Felix", "Finn",
	"Flora", "Floyd", "Forrest", "Fox", "Franky", "Freya", "Fritz", "Gage", "Gail", "Gary",
	"Gemma", "Gene", "Gia", "Gideon", "Gina", "Gordon", "Grace", "Graham", "Grant", "Greg",
	"Griffin", "Gus", "Gwen", "Hailey", "Hank", "Hanna", "Harper", "Harvey", "Hayden", "Heidi",
	"Hector", "Henry", "Holly", "Homer", "Howard", "Hudson", "Hugo", "Ian", "Ida", "Ike", "Ines",
	"Iris", "Irving", "Isaac", "Isla", "Ivan", "Jace", "Jackson", "Jacob", "Jake", "James", "Jane",
	"Jason", "Jax", "Jed", "Jeff", "Jenny", "Jeremy", "Jesse", "Jill", "Jim", "Joan", "Joanna",
	"Joe", "Joey", "John", "Jordan", "Jorge", "Josh", "Juan", "Jude", "Julia", "Julian", "Juno",
	"Kai", "Kaleb", "Kara", "Karen", "Kate", "Kayla", "Keanu", "Keith", "Kelly", "Ken", "Kenji",
	"Kenny", "Kevin", "Kiara", "Kim", "Kira", "Kirk", "Kobe", "Kody", "Kyle", "Kylie", "Lana",
	"Lane", "Lara", "Laura", "Lauren", "Leah", "Leia", "Leif", "Lenny", "Leo", "Leroy", "Levi",
	"Lewis", "Lila", "Lily", "Linda", "Liv", "Liz", "Logan", "Lola", "Lorenzo", "Louis", "Luca",
	"Lucia", "Lucy", "Luke", "Lulu", "Lyle", "Mabel", "Mac", "Maddie", "Maddox", "Mae", "Maia",
	"Malcolm", "Marco", "Marcus", "Maria", "Mario", "Mark", "Marlow", "Marshall", "Martin",
	"Marvin", "Mary", "Mateo", "Matt", "Maurice", "Max", "Maxine", "Maya", "Meg", "Mel", "Melody",
	"Mia", "Michael", "Mick", "Miguel", "Mika", "Mila", "Milo", "Mindy", "Miriam", "Mitch", "Mona",
	"Morgan", "Morris", "Murphy", "Myles", "Nadia", "Naomi", "Nash", "Nate", "Nathan", "Nell",
	"Nero", "Nick", "Nigel", "Nikki", "Noah", "Nolan", "Nora", "Oakley", "Odell", "Oliver",
	"Olivia", "Omar", "Opal", "Orion", "Oscar", "Otis", "Owen", "Pablo", "Paige", "Parker", "Pat",
	"Paul", "Pax", "Pearl", "Penny", "Percy", "Pete", "Peyton", "Phil", "Pierce", "Piper", "Polly",
	"Preston", "Priya", "Quincy", "Quinn", "Rafael", "Ralph", "Ramon", "Raul", "Ray", "Rebel",
	"Reece", "Reggie", "Remy", "Rene", "Rhett", "Rhys", "Riley", "Rita", "River", "Robin", "Rocco",
	"Rod", "Roland", "Rolf", "Ron", "Rory", "Rose", "Ross", "Roxy", "Ruby", "Rudy", "Russ", "Ryan",
	"Ryder", "Sally", "Sam", "Sandy", "Sara", "Sasha", "Sawyer", "Scarlett", "Scout", "Sean",
	"Selena", "Seth", "Shane", "Shaun", "Shawn", "Shelby", "Sienna", "Silas", "Skye", "Sloane",
	"Sonny", "Spencer", "Stacy", "Stella", "Stephen", "Steve", "Stuart", "Sue", "Susan", "Sven",
	"Sylvia", "Tad", "Talia", "Tanner", "Tara", "Tate", "Ted", "Teddy", "Teresa", "Terry", "Theo",
	"Thomas", "Tia", "Tilly", "Tim", "Tina", "Toby", "Tom", "Toni", "Tony", "Tracy", "Travis",
	"Trevor", "Tricia", "Trina", "Troy", "Tucker", "Tyler", "Ulric", "Uma", "Val", "Valerie",
	"Vaughn", "Vern", "Vernon", "Vicky", "Victor", "Viola", "Virgil", "Vivian", "Wade", "Walker",
	"Wally", "Walt", "Ward", "Wayne", "Wendell", "Wes", "Wesley", "Will", "Willie", "Willow",
	"Winnie", "Winston", "Woody", "Xander", "Xavier", "Yara", "Yasmin", "Yuki", "Yusuf", "Yvette",
	"Zach", "Zane", "Zeke", "Zena", "Zeus", "Ziggy", "Zion", "Zola",
]


## A name not in [param taken], chosen from [param salt]. [param pool] is tried first, for a game
## with its own theme, and [constant POOL] once the theme runs out; [param prefix] goes in front
## ("[BOT] " for a game that wants it).
static func pick(taken: Array, salt: int, pool: Array = [], prefix: String = "") -> String:
	var pools: Array = [POOL] if pool.is_empty() else [pool, POOL]
	var used := {}
	for t in taken:
		used[String(t)] = true
	var at := GSRandomStream.new(salt).stream(&"gs_bot_names").unit_at(0)
	for round_ in range(1, 100):
		for names: Array in pools:
			var start := int(at * float(names.size()))
			for i in range(names.size()):
				var base := String(names[(start + i) % names.size()])
				var candidate := prefix + (base if round_ == 1 else "%s %d" % [base, round_])
				if not used.has(candidate):
					return candidate
	return prefix + "%s %d" % [String(pools[0][0]), salt]


## [param count] different names at once, for a server that fills its bots in one go.
static func batch(count: int) -> PackedStringArray:
	var taken: Array = []
	for i in count:
		taken.append(pick(taken, i))
	return PackedStringArray(taken)

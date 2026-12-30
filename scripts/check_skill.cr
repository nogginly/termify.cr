# Check the skill for building with Vision, so that a change to the API cannot leave
# it wrong unnoticed.
#
# Usage:
#
#   crystal run scripts/check_skill.cr
#
# The blocks of Crystal in each Markdown file, from top to bottom, are one program.
# This compiles each of them, runs the one that is a spec, and checks that every
# registered theme section is listed and that every file mentioned exists. An error
# names the line of the Markdown.

require "../src/termify/vision"
require "../src/termify/vision/markdown"

SKILL        = Path["skills/termify-vision"]
FENCE        = "```"
FENCE_START  = "```crystal"
SPEC_REQUIRE = %(require "spec")

# A file of the skill, as mentioned in its text.
REFERENCE = /`((?:references\/)?[a-z]+\.md)`/

# The Crystal in *markdown*, with every other line left empty, so that the line numbers
# are the same.
def program(markdown : String) : String
  inside = false
  String.build do |source|
    markdown.each_line do |line|
      if inside
        inside = line != FENCE
        source << line if inside
      else
        inside = line == FENCE_START
      end
      source << '\n'
    end
  end
end

# Compile *source*, or run it if it is a spec. Returns whether that worked.
def works?(source : String, name : String) : Bool
  file = File.tempfile(name, ".cr", &.print(source))
  command = source.includes?(SPEC_REQUIRE) ? ["run"] : ["build", "--no-codegen"]
  path = `crystal env CRYSTAL_PATH`.strip
  Process.run("crystal", command + [file.path], env: {"CRYSTAL_PATH" => "src#{Process::PATH_DELIMITER}#{path}"},
    output: STDOUT, error: STDERR).success?
ensure
  file.try(&.delete)
end

# The files that *markdown* mentions and that are not there, looked for beside it and from
# the top of the skill.
def missing(markdown : String, folder : Path) : Array(String)
  names = markdown.scan(REFERENCE).map(&.[1]).uniq!
  names.reject { |name| File.exists?(folder / name) || File.exists?(SKILL / name) }
end

problems = [] of String
Dir.glob(SKILL / "**" / "*.md").sort.each do |path|
  markdown = File.read(path)
  puts "Checking #{path}"
  problems << "#{path} does not work" unless works?(program(markdown), Path[path].stem)
  missing(markdown, Path[path].parent).each { |name| problems << "#{path} mentions #{name}, which is not there" }
end

app = File.read(SKILL / "references" / "app.md")
rows = app.lines.select(&.starts_with?('|'))
states = Termify::Vision::Theme.registry.map { |section, names| {section, names, "state"} }
symbols = Termify::Vision::Theme.symbols.map { |section, names| {section, names, "symbol"} }
(states + symbols).each do |section, names, kind|
  listed = rows.select(&.includes?("`#{section}`"))
  problems << "app.md does not list section #{section}" if listed.empty?
  absent = names.reject { |name| listed.any?(&.includes?("`#{name}`")) }
  problems << "app.md does not list #{kind} #{absent.join(", ")} for section #{section}" unless absent.empty?
end

problems.each { |problem| STDERR.puts problem }
exit 1 unless problems.empty?
puts "The skill is correct."

# convert_kit_to_yaml.rb - Convert a kit with Ruby (.rb) seed files to the YAML kit format
#
# Dradis kits used to configure report template properties, mappings and
# Rules Engine rules with Ruby seed files (<template>.rb, mappings_seed.rb and
# rules_seed.rb). Newer Dradis versions only accept YAML seed files and reject
# kits that include any .rb file. This script converts an old kit to the new
# format.
#
# The script runs the kit's .rb files, so it asks for confirmation first.
# The seed files run against small stand-in classes that record what they
# create; nothing is written to the database. The YAML is then written with
# the same code Dradis uses when downloading a kit.
#
# Copyright (C) 2026 Security Roots Ltd.
#
# This file is part of the Dradis Pro Scripting Examples (DPSE) collection.
# The collection can be found at
#   https://github.com/securityroots/dradispro-scripting
#
# DPSE free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 2 of the License, or
# (at your option) any later version.
#
# DPSE is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with DPSE.  If not, see <http://www.gnu.org/licenses/>.
#
# USAGE:
# scp the script and the kit to /opt/dradispro/dradispro/current/, then run the following as dradispro:
# $ cd /opt/dradispro/dradispro/current/
# $ RAILS_ENV=production bundle exec rails runner convert_kit_to_yaml.rb <old_kit.zip> [<new_kit.zip>]
#
# This creates <old_kit>-yaml.zip (or <new_kit.zip>), ready to upload in
# Templates > Kit Upload. Files other than the .rb seeds are copied unchanged.
#
# Requires a Dradis Pro >=5.6.0

# Stand-ins for the classes the seed files call. Seed files are loaded inside
# this module, so `Mapping`, `Dradis::Pro::Rules::...` etc. resolve to these
# classes instead of the real models.
module KitSeeds
  Record = Struct.new(:id, :name) do
    def try(method) = public_send(method)
  end

  def self.reset! = @data = { mappings: [], rules: [] }

  def self.data = @data

  # The kit's report template files, keyed by template title. Filled in while
  # converting the template properties seeds, before the mappings seed runs.
  def self.templates_by_title = @templates_by_title ||= Hash.new { |hash, title| hash[title] = [] }

  class ReportTemplateProperties
    def self.create_from_hash!(options) = KitSeeds.data[:rtp] = options

    # Dradis attaches imported mappings to the template with the same file
    # name, so a lookup by title is turned into that template's file name.
    def self.find_by(title: nil, template_file: nil)
      files =
        if template_file
          KitSeeds.templates_by_title.values.flatten & [template_file]
        else
          KitSeeds.templates_by_title.fetch(title, [])
        end
      raise "no report template in the kit matches #{template_file || title}" if files.empty?
      raise "more than one report template in the kit has the title #{title}" if files.size > 1

      KitSeeds.data[:template_file] = files.first
      Record.new(0)
    end

    def self.find_by_title(title) = find_by(title: title)
  end

  class Mapping
    def self.create(component:, source:, **)
      template_file = KitSeeds.data[:template_file] || raise('Mapping.create called before looking up its report template')
      mapping = { 'template_file' => template_file, 'component' => component.to_s, 'source' => source.to_s, 'fields' => [] }
      KitSeeds.data[:mappings] << mapping
      # The mapping itself is its id, so MappingField.create(mapping_id: mapping1.id) gets it back.
      Record.new(mapping)
    end

    singleton_class.alias_method :create!, :create
  end

  class MappingField
    # mapping_id is either a Mapping created above or, in kits exported with
    # older scripts, a number from the source instance. In that case the field
    # belongs to the latest mapping.
    def self.create(mapping_id:, source_field:, destination_field:, content:)
      mapping = mapping_id.is_a?(Hash) ? mapping_id : KitSeeds.data[:mappings].last
      mapping['fields'] << { 'source_field' => source_field, 'destination_field' => destination_field, 'content' => content }
    end

    singleton_class.alias_method :create!, :create
  end

  # Some old kits read tag names from the sample project:
  #   Project.last.tags.find_by(name: '!d62728_high').try(:name)
  class Project
    def self.last = new

    def tags = self

    def find_by(name:) = Record.new(0, name)
  end

  # One stand-in per Rules Engine class that kits can create, taken from the
  # list Dradis accepts when importing rules_seed.yml.
  Dradis::Pro::Rules::Rule::Yaml::TYPES.each do |kind, types|
    types.each do |type, definition|
      *namespaces, class_basename = definition[:class].split('::')
      parent = namespaces.inject(self) do |mod, ns|
        mod.const_defined?(ns, false) ? mod.const_get(ns, false) : mod.const_set(ns, Module.new)
      end

      parent.const_set(class_basename, Class.new do
        define_singleton_method(:where) { |*| [] }
        define_singleton_method(:create!) do |name: nil, rule: nil, properties: {}|
          if kind == :rule
            (KitSeeds.data[:rules] << { 'name' => name, 'type' => type }).last
          else
            item = { 'type' => type }
            properties = properties.deep_stringify_keys.transform_values { |v| v.is_a?(Symbol) ? v.to_s : v }
            # Dradis rejects the whole rules seed if a property isn't one it knows.
            unknown = properties.keys - definition[:properties]
            raise "#{class_basename} has properties Dradis doesn't support: #{unknown.join(', ')}" if unknown.any?

            item['properties'] = properties if properties.present?
            (rule["#{kind}s"] ||= []) << item
          end
        end
      end)
    end
  end
end

REPORT_SEED = %r{\Akit/templates/reports/(excel|html_export|word)/([^/]+)\.rb\z}

# Builds the template properties YAML with the same code Dradis uses when
# downloading a kit (ReportTemplateProperties#to_kit_yaml).
def template_properties_yaml(options, template_file)
  defaults = {
    content_block_fields: {},
    document_properties: [],
    evidence_fields: [],
    issue_fields: []
  }
  options = defaults.merge(options)
  options[:sort_fields] ||= [options[:sort_field]].compact
  options.delete(:sort_field)
  # Older kits stored Text fields with allowed values as type 'string'; Dradis
  # converts those to list fields on import, and the field list needs them
  # converted before it can be built.
  attrs = ReportTemplateProperties.send(:convert_legacy_string_fields, options.except(:definition_file))

  ReportTemplateProperties.new(attrs.merge(template_file: template_file)).to_kit_yaml
end

# Lists the seed files that are about to run and asks the user to confirm.
def confirm_running?(seeds)
  puts <<~WARNING
    WARNING: this script runs the following Ruby files from the kit:

    #{seeds.map { |name| "  #{name}" }.join("\n")}

    Ruby files can run any code on this machine. Only continue if you trust
    this kit, e.g. your own team built it.

  WARNING
  print "Type 'yes' to continue: "
  $stdout.flush

  $stdin.gets&.strip == 'yes'
end

# Runs one seed file and returns its YAML.
def convert_seed(dir, name)
  KitSeeds.reset!
  load File.join(dir, name), KitSeeds

  case name
  when 'kit/mappings_seed.rb' then KitSeeds.data[:mappings].to_yaml
  when 'kit/rules_seed.rb' then KitSeeds.data[:rules].to_yaml
  when REPORT_SEED
    plugin, basename = Regexp.last_match.captures
    options = KitSeeds.data[:rtp] || raise('no ReportTemplateProperties.create_from_hash! call')
    template = Dir[File.join(dir, 'kit', 'templates', 'reports', plugin, "#{basename}.*")].reject { |f| f.end_with?('.rb') }.first
    raise 'the report template file it belongs to is missing from the kit' unless template

    template_file = File.basename(template)
    # Dradis titles a template after its file name when the seed sets no title.
    title = options[:title].presence || File.basename(template_file, '.*')
    KitSeeds.templates_by_title[title] << template_file

    template_properties_yaml(options, template_file)
  else
    raise 'not a kit seed file; remove it from the kit or convert it by hand'
  end
end

if ARGV.empty? || ARGV.size > 2
  puts "Usage:\n\tRAILS_ENV=production bundle exec rails runner #{$0} <old_kit.zip> [<new_kit.zip>]"
  exit 1
end

input = ARGV[0]
output = ARGV[1] || input.sub(/(\.zip)?\z/, '-yaml.zip')
abort "#{input} not found" unless File.file?(input)
abort "#{output} already exists, choose another output file" if File.exist?(output)

Dir.mktmpdir do |dir|
  converted = {}

  Zip::File.open(input) do |zip|
    zip.each do |entry|
      path = File.expand_path(entry.name, dir)
      abort "Unexpected path in kit: #{entry.name}" unless path.start_with?("#{dir}/")
      next if entry.directory?

      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, entry.get_input_stream.read)
    end

    seeds = zip.entries.map(&:name).grep(/\.rb\z/)
    abort "No .rb files found in #{input}; nothing to convert." if seeds.empty?

    abort 'Conversion cancelled.' unless confirm_running?(seeds)

    # Mappings name their template, so convert the template properties first.
    seeds = seeds.partition { |name| name != 'kit/mappings_seed.rb' }.flatten
    seeds.each do |name|
      yaml = convert_seed(dir, name)
      YAML.safe_load(yaml) # Dradis reads kits with safe_load
      converted[name] = yaml
    rescue StandardError, ScriptError => e
      abort "Could not convert #{name}: #{e.message}"
    end

    Zip::File.open(output, create: true) do |out|
      zip.each do |entry|
        if entry.directory?
          out.mkdir(entry.name.chomp('/'))
        elsif converted.key?(entry.name)
          out.get_output_stream(entry.name.sub(/\.rb\z/, '.yml')) { |io| io.write(converted[entry.name]) }
        else
          out.get_output_stream(entry.name) { |io| io.write(entry.get_input_stream.read) }
        end
      end
    end
  end

  converted.each_key { |name| puts "Converted #{name} -> #{name.sub(/\.rb\z/, '.yml')}" }
  puts "New kit: #{output}"
end

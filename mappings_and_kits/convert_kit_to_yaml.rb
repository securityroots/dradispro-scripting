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
# Requires a Dradis Pro version that imports YAML kits.

unless defined?(Dradis::Pro::Rules::Rule::YAML_TYPES) && ReportTemplateProperties.method_defined?(:to_kit_yaml)
  abort 'This Dradis version does not support YAML kits. Upgrade Dradis before converting kits.'
end

# Stand-ins for the classes the seed files call. Seed files are loaded inside
# this module, so `Mapping`, `Dradis::Pro::Rules::...` etc. resolve to these
# classes instead of the real models.
module KitSeeds
  Record = Struct.new(:id, :name) do
    def try(method) = public_send(method)
  end

  def self.reset! = @data = { mappings: [], rules: [] }

  def self.data = @data

  class ReportTemplateProperties
    def self.create_from_hash!(options) = KitSeeds.data[:rtp] = options

    # Mappings find their template by title, which defaults to the template
    # file name without its extension.
    def self.find_by(title: nil, template_file: nil)
      KitSeeds.data[:rtp_title] = title || File.basename(template_file, '.*')
      Record.new(0)
    end

    def self.find_by_title(title) = find_by(title: title)
  end

  class Mapping
    def self.create(component:, source:, **)
      rtp_title = KitSeeds.data[:rtp_title] || raise('Mapping.create called before looking up its report template')
      mapping = { 'rtp_title' => rtp_title, 'component' => component.to_s, 'source' => source.to_s, 'fields' => [] }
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
  Dradis::Pro::Rules::Rule::YAML_TYPES.each do |kind, types|
    types.each do |type, class_name|
      *namespaces, class_basename = class_name.split('::')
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
            item['properties'] = properties.deep_stringify_keys.transform_values { |v| v.is_a?(Symbol) ? v.to_s : v } if properties.present?
            (rule["#{kind}s"] ||= []) << item
          end
        end
      end)
    end
  end
end

REPORT_SEED = %r{\Akit/templates/reports/(excel|html_export|word)/([^/]+)\.rb\z}

# Hand-written seeds sometimes use symbols (`type: :string`), which
# YAML.safe_load rejects. Keys stay as they are.
def symbol_values_to_strings(value)
  case value
  when Hash then value.transform_values { |v| symbol_values_to_strings(v) }
  when Array then value.map { |v| symbol_values_to_strings(v) }
  when Symbol then value.to_s
  else value
  end
end

# Builds the template properties YAML with the same code Dradis uses when
# downloading a kit (ReportTemplateProperties#to_kit_yaml).
def template_properties_yaml(options, template_file)
  options = { content_block_fields: {}, document_properties: [], evidence_fields: [], issue_fields: [] }.merge(symbol_values_to_strings(options))
  options[:sort_fields] ||= [options[:sort_field]].compact
  options.delete(:sort_field)
  # Older kits stored Text fields with allowed values as type 'string'; Dradis
  # converts those to list fields on import, and the field list needs them
  # converted before it can be built.
  attrs = ReportTemplateProperties.send(:convert_legacy_string_fields, options.except(:definition_file))

  ReportTemplateProperties.new(attrs.merge(template_file: template_file)).to_kit_yaml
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

    template_properties_yaml(options, File.basename(template))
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

    puts <<~WARNING
      WARNING: this script runs the following Ruby files from the kit:

      #{seeds.map { |name| "  #{name}" }.join("\n")}

      Ruby files can run any code on this machine. Only continue if you trust
      this kit, e.g. your own team built it.

    WARNING
    print "Type 'yes' to continue: "
    $stdout.flush
    abort 'Conversion cancelled.' unless $stdin.gets&.strip == 'yes'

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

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
# create; nothing is written to the database.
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
# $ bundle exec ruby convert_kit_to_yaml.rb <old_kit.zip> [<new_kit.zip>]
#
# This creates <old_kit>-yaml.zip (or <new_kit.zip>), ready to upload in
# Templates > Kit Upload. Files other than the .rb seeds are copied unchanged.

require 'fileutils'
require 'tmpdir'
require 'yaml'
require 'zip'

# -- Stand-ins for the classes the seed files call ----------------------------

Record = Struct.new(:id, :name) do
  def try(method) = public_send(method)
end

class ReportTemplateProperties
  def self.create_from_hash!(options) = $seed[:rtp] = options

  # Mappings find their template by title, which defaults to the template
  # file name without its extension.
  def self.find_by(title: nil, template_file: nil)
    $seed[:rtp_title] = title || File.basename(template_file, '.*')
    Record.new(0)
  end

  def self.find_by_title(title) = find_by(title: title)
end

class Mapping
  def self.create(component:, source:, **)
    raise 'Mapping.create called before looking up its report template' unless $seed[:rtp_title]

    mapping = { 'rtp_title' => $seed[:rtp_title], 'component' => component, 'source' => source, 'fields' => [] }
    $seed[:mappings] << mapping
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
    mapping = mapping_id.is_a?(Hash) ? mapping_id : $seed[:mappings].last
    mapping['fields'] << { 'source_field' => source_field, 'destination_field' => destination_field, 'content' => content }
  end

  singleton_class.alias_method :create!, :create
end

class Project
  def self.last = new

  def tags = self

  def find_by(name:) = Record.new(0, name)
end

module Dradis; module Pro; module Rules
  TYPES = {
    'Rules' => { 'AndRule' => 'and', 'OrRule' => 'or' },
    'Conditions' => { 'FieldCondition' => 'field', 'MatchAllCondition' => 'match_all' },
    'Actions' => {
      'ChangeValueAction' => 'change_value', 'DiscardAction' => 'discard', 'FindMatchAction' => 'find_match',
      'SwapBodyAction' => 'swap_body', 'SwapUuidAction' => 'swap_uuid', 'TagAction' => 'tag'
    }
  }.freeze

  TYPES.each do |namespace, classes|
    mod = const_set(namespace, Module.new)
    classes.each do |class_name, type|
      mod.const_set(class_name, Class.new do
        define_singleton_method(:where) { |*| [] }
        define_singleton_method(:create!) do |name: nil, rule: nil, properties: {}|
          if namespace == 'Rules'
            ($seed[:rules] << { 'name' => name, 'type' => type }).last
          else
            item = { 'type' => type }
            item['properties'] = properties unless properties.empty?
            (rule[namespace.downcase] ||= []) << item
          end
        end
      end)
    end
  end
end; end; end

# -- Conversion ---------------------------------------------------------------

def stringify(value)
  case value
  when Array then value.map { |v| stringify(v) }
  when Hash then value.to_h { |k, v| [k.to_s, stringify(v)] }
  when Symbol then value.to_s
  else value
  end
end

def fields(list)
  (list || []).map { |f| { 'name' => f[:name], 'type' => f[:type], 'values' => f[:values] } }
end

# Runs one seed file and returns its YAML.
def convert_seed(path, name)
  $seed = { mappings: [], rules: [] }
  load path

  data =
    case name
    when 'kit/mappings_seed.rb' then $seed[:mappings]
    when 'kit/rules_seed.rb' then $seed[:rules]
    when %r{\Akit/templates/reports/(excel|html_export|word)/([^/]+)\.rb\z}
      plugin, basename = Regexp.last_match.captures
      rtp = $seed[:rtp] || raise('no ReportTemplateProperties.create_from_hash! call')
      {
        # Dradis appends the template extension, which is '.html.erb' for HTML templates.
        'definition_file' => plugin == 'html_export' ? basename.delete_suffix('.html') : basename,
        'plugin_name' => rtp[:plugin_name],
        'title' => rtp[:title],
        'document_properties' => rtp[:document_properties] || [],
        'evidence_fields' => fields(rtp[:evidence_fields]),
        'issue_fields' => fields(rtp[:issue_fields]),
        'content_block_fields' => (rtp[:content_block_fields] || {}).transform_values { |list| fields(list) },
        'sort_fields' => rtp[:sort_fields] || [rtp[:sort_field]].compact
      }.compact
    else
      raise "not a kit seed file; remove it from the kit or convert it by hand"
    end

  yaml = stringify(data).to_yaml
  YAML.safe_load(yaml) # Dradis reads kits with safe_load
  yaml
end

if ARGV.empty? || ARGV.size > 2
  puts "Usage:\n\tbundle exec ruby #{$0} <old_kit.zip> [<new_kit.zip>]"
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
      converted[name] = convert_seed(File.join(dir, name), name)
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

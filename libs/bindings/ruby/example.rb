#!/usr/bin/env ruby
# frozen_string_literal: false

require "postscriptbarcode"

if ARGV.length > 0
  bwipp = Postscriptbarcode::BWIPP.new(filename: ARGV[0])
  puts "Version: " + bwipp.get_version
else
  bwipp1 = Postscriptbarcode::BWIPP.new(
    filename: File.dirname(__FILE__) + "/../../../build/monolithic_package/barcode.ps")
  bwipp = Postscriptbarcode::BWIPP.new(
    filename: File.dirname(__FILE__) + "/../../../build/monolithic/barcode.ps")

  puts "Packaged version: " + bwipp1.get_version
  puts "Unpackaged version: " + bwipp.get_version

  puts "Packaged lines: " + bwipp1.emit_all_resources.count("\n").to_s
end

puts "Unpackaged lines: " + bwipp.emit_all_resources.count("\n").to_s

puts "qrcode resource lines: " + bwipp.emit_required_resources("qrcode").count("\n").to_s
puts "emit_exec lines: " + bwipp.emit_exec("qrcode", "Hello World", "eclevel=M").count("\n").to_s

encoders = bwipp.list_encoders
puts "Encoders: " + encoders.length.to_s

families = bwipp.list_families
puts "Families: " + families.length.to_s
families.each do |family|
  members = bwipp.list_family_members(family)
  puts "  #{family}: #{members.length} members"
end

props = bwipp.list_properties("qrcode")
puts "qrcode properties: " + props.length.to_s
props.each do |prop|
  puts "  #{prop}: #{bwipp.get_property("qrcode", prop)}"
end

prop_hash = bwipp.get_properties("qrcode")
puts "qrcode property pairs: " + prop_hash.length.to_s
prop_hash.each do |key, val|
  puts "  #{key}: #{val}"
end

puts "Hex string: " + bwipp.emit_pshexstr("Hello")

tmpl = bwipp.emit_template(
  "%dat %opt %enc /uk.co.terryburton.bwipp findresource exec",
  "qrcode", "Hello World", "eclevel=M")
puts "Template lines: " + tmpl.count("\n").to_s

# Data and options may contain zero bytes
raise "emit_pshexstr dropped a zero byte" unless
  bwipp.emit_pshexstr("A\0B") == "<410042>"
raise "emit_template dropped a zero byte" unless
  bwipp.emit_template("%dat %opt", "qrcode", "A\0B", "a\0b") ==
    "<410042> <610062>"
raise "emit_exec dropped a zero byte" unless
  bwipp.emit_exec("qrcode", "A\0B", "a\0b").include?("<410042>\n<610062>\n")

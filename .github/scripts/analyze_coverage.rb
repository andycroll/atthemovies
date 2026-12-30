#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "open3"
require "securerandom"

class CoverageAnalyzer
  CHANGED_FILES_THRESHOLD = 90
  VALID_REF_PATTERN = /\A[a-zA-Z0-9_\-\.\/]+\z/
  VALID_SHA_PATTERN = /\A[a-f0-9]{40}\z/i

  FileCoverage = Data.define(:file, :covered, :total) do
    def percentage
      total.positive? ? (covered.to_f / total * 100).round(1) : 0
    end
  end

  def initialize(coverage_path:, base_ref:)
    @coverage_path = File.expand_path(coverage_path)
    @base_ref = validated_reference(base_ref)
    @data = JSON.parse(File.read(@coverage_path))
  end

  def write_metrics(output_file: nil)
    to_hash.each do |key, value|
      write_output("#{key}=#{value}", output_file:)
    end
  end

  def write_pr_comment(output_file: nil)
    write_output(pr_comment_body)
    return unless output_file

    delimiter = "EOF_#{SecureRandom.hex(8)}"
    File.write(output_file, "pr_comment<<#{delimiter}\n#{pr_comment_body}\n#{delimiter}\n", mode: "a")
  end

  def pr_comment_body
    [
      pr_coverage_summary,
      "-----",
      "✅ Project coverage is #{project_coverage}% (#{project_covered_lines} of #{project_total_lines} lines)"
    ].join("\n")
  end

  def to_hash
    {
      project_coverage: project_coverage,
      project_covered_lines: project_covered_lines,
      project_total_lines: project_total_lines,
      pr_coverage: pr_coverage,
      pr_covered_lines: pr_covered_lines,
      pr_total_lines: pr_total_lines,
      pr_changed_files: pr_changed_files,
      pr_coverage_success: pr_coverage_success
    }
  end

  # Project coverage accessors
  def project_total_lines    = @data["metrics"]["total_lines"]
  def project_covered_lines  = @data["metrics"]["covered_lines"]
  def project_coverage       = (project_covered_lines.to_f / project_total_lines * 100).round(2)

  # PR coverage accessors
  def pr_changed_files   = changed_file_coverages.size
  def pr_total_lines     = changed_file_coverages.sum(&:total)
  def pr_covered_lines   = changed_file_coverages.sum(&:covered)
  def pr_coverage        = pr_total_lines.positive? ? (pr_covered_lines.to_f / pr_total_lines * 100).round(2) : nil
  def pr_coverage_success = pr_coverage.nil? || pr_coverage >= CHANGED_FILES_THRESHOLD

  private

  def write_output(line, output_file: nil)
    puts line
    File.write(output_file, "#{line}\n", mode: "a") if output_file
  end

  def pr_covered?
    pr_covered_lines == pr_total_lines
  end

  def pr_coverage_summary
    if pr_total_lines.positive?
      headline = pr_covered? ? "✅ *All New Code Covered*" : "⚠️ *Coverage Missing*"
      "#{headline}\nPull request coverage is #{pr_coverage}% (#{pr_covered_lines} of #{pr_total_lines} lines across #{pr_changed_files} files)"
    else
      "ℹ️ *No Coverable Lines Changed*"
    end
  end

  def validated_reference(ref)
    return ref if ref.match?(VALID_REF_PATTERN) || ref.match?(VALID_SHA_PATTERN)

    raise ArgumentError, "Invalid git ref: #{ref.inspect}"
  end

  # Returns Hash<String, Array<Integer>> mapping each changed file to the
  # new-file line numbers (1-based) added by the diff. Non-coverable lines
  # (blank, comments, `end` keywords) are kept here and dropped automatically
  # in changed_file_coverages because SimpleCov reports them as nil.
  def added_lines_by_file
    @added_lines_by_file ||= begin
      diff, _, status = Open3.capture3(
        "git", "diff",
        "origin/#{@base_ref}...HEAD",
        "--no-color", "-U0",
        "--", "app/**/*.rb", "lib/**/*.rb"
      )
      return {} unless status.success?

      current_file = nil
      current_line = nil
      diff.each_line.with_object({}) do |line, files|
        if line.start_with?("diff --git")
          current_file = line.match(%r{b/(.+)$})&.[](1)
          current_line = nil
        elsif line.start_with?("@@")
          # Hunk header: @@ -a[,b] +c[,d] @@  →  new-file lines start at c
          match = line.match(/\+(\d+)/)
          current_line = match ? Integer(match[1]) : nil
        elsif current_file && current_line && line.start_with?("+") && !line.start_with?("+++")
          (files[current_file] ||= []) << current_line
          current_line += 1
        elsif current_file && current_line && line.start_with?(" ")
          # Context line — advances new-file position (rare with -U0).
          current_line += 1
        end
        # `-` and `---` lines don't advance the new-file position.
      end
    end
  end

  # Patch coverage: score only the lines this PR added. Files where every added
  # line is non-coverable (blank, comments) are dropped so they don't drag the
  # numerator/denominator. This keeps pre-existing uncovered code in the same
  # file from being charged to the PR.
  def changed_file_coverages
    @changed_file_coverages ||= added_lines_by_file.filter_map do |file, line_numbers|
      coverage_data = coverage_by_path.dig(File.expand_path(file), "coverage")
      coverage_data = coverage_data["lines"] if coverage_data.is_a?(Hash)
      next unless coverage_data

      coverable = line_numbers.filter_map { |n| coverage_data[n - 1] }
      next if coverable.empty?

      FileCoverage.new(file:, covered: coverable.count(&:positive?), total: coverable.size)
    end
  end

  def coverage_by_path
    @coverage_by_path ||= @data["files"].to_h { |f| [f["filename"], f] }
  end
end

if __FILE__ == $PROGRAM_NAME
  begin
    analyzer = CoverageAnalyzer.new(
      coverage_path: ENV.fetch("COVERAGE_JSON", "coverage/coverage.json"),
      base_ref: ENV.fetch("BASE_REF", "main")
    )

    output_file = ENV["GITHUB_OUTPUT"]
    analyzer.write_metrics(output_file:)
    analyzer.write_pr_comment(output_file:)
  rescue ArgumentError => e
    warn "::error::#{e.message}"
    exit 1
  end
end

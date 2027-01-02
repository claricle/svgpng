# frozen_string_literal: true

require "spec_helper"
require "open3"
require "rake"
require "tmpdir"
require_relative "../../bench/check_budgets"

RSpec.describe "rasterization budget gate" do
  let(:root) { File.expand_path("../..", __dir__) }
  let(:summary) do
    { "schema" => Rasterize::SCHEMA, "fixtures" => Rasterize::BUDGETS.transform_values(&:dup) }
  end

  around { |example| Dir.mktmpdir { |directory| Dir.chdir(directory) { example.run } } }

  def check(override)
    File.write("summary.json", JSON.generate(summary))
    Open3.capture3({ "SVGPNG_PERF_BUDGET_OVERRIDE" => override }, RbConfig.ruby,
                   File.join(root, "bench/check_budgets.rb"), "summary.json")
  end

  context "when a measurement is over budget" do
    before { summary.fetch("fixtures").fetch("alpha.svg")["max_rss_bytes"] += 1 }

    it "fails without the override" do
      _output, errors, status = check("false")
      expect(status).not_to be_success
      expect(errors).to include("alpha.svg max_rss_bytes")
    end

    it "passes with the override and still reports the overrun" do
      _output, errors, status = check("true")
      expect(status).to be_success
      expect(errors).to include("perf-budget-override", "alpha.svg max_rss_bytes")
    end
  end

  it "does not let the override excuse an incomplete report" do
    summary.fetch("fixtures").delete("alpha.svg")
    expect(check("true").last).not_to be_success
  end

  describe "workflow concurrency group" do
    # Resolves the `a || b` context lookups that the group expression uses.
    def group(event_name:, ref_name:, number: nil)
      context = { "github.event_name" => event_name, "github.ref_name" => ref_name,
                  "github.head_ref" => (ref_name if number), "github.event.pull_request.number" => number }
      template = YAML.safe_load_file(File.join(root, ".github/workflows/benchmark.yml"))
                     .fetch("concurrency").fetch("group")
      template.gsub(/\$\{\{(.*?)\}\}/) do
        Regexp.last_match(1).split("||").filter_map { |name| context.fetch(name.strip) }.first.to_s
      end
    end

    def pull_request(number, branch)
      group(event_name: "pull_request", ref_name: branch, number: number)
    end

    it "separates pull requests that share a branch name" do
      expect(pull_request(1, "patch-1")).not_to eq(pull_request(2, "patch-1"))
    end

    it "keeps a pull request from main apart from the nightly and manual runs" do
      others = %w[schedule workflow_dispatch].map { |event| group(event_name: event, ref_name: "main") }
      expect([pull_request(1, "main"), *others].uniq.length).to eq(3)
    end

    it "still supersedes earlier runs of the same pull request" do
      expect(pull_request(1, "patch-1")).to eq(pull_request(1, "patch-1"))
    end
  end

  it "writes the summary JSON from rake bench" do
    previous = Rake.application
    Rake.application = Rake::Application.new
    load File.join(root, "rakelib/bench.rake")
    stub_const("ENV", ENV.to_h.merge("SVGPNG_TEST_NATIVE_LIBRARY" => "library")
                              .except("SVGPNG_BENCH_OUTPUT"))
    allow(Rasterize).to receive(:run).with(library: "library", iterations: 3).and_return(summary)

    expect { Rake::Task["bench"].invoke("3") }.to output(/bench-summary/).to_stdout
    expect(JSON.parse(File.read("tmp/bench-summary.json"))).to eq(summary)
  ensure
    Rake.application = previous
  end
end

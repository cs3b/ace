require "json"; ENV["BUNDLE_GEMFILE"] ||= File.join(ENV.fetch("ACE_RELEASE"), "Gemfile"); require "bundler/setup"; require "ace/overseer"
class StubResponse; attr_reader :parsed_json; def initialize(j); @parsed_json = j; end; end
class StubExecutor
  def initialize(path, pid); @path, @pid = path, pid; end
  def pane_get(pane) StubResponse.new({"result"=>{"pane"=>{"pane_id"=>pane,"agent"=>"pi","terminal_id"=>"term_x","agent_session"=>{"agent"=>"pi","kind"=>"path","value"=>@path}}}}) end
  def pane_process_info(_p) StubResponse.new({"result"=>{"process_info"=>{"foreground_processes"=>[{"pid"=>@pid}]}}}) end
end
session, pid, root = ARGV[0], Integer(ARGV[1]), ARGV[2]
FAKE = ARGV[3] == "fake"
prompt = File.read("/tmp/wo4-first-prompt.txt")
r = Ace::Overseer::Molecules::EyesSessionEvidence.new(executor: StubExecutor.new(session, pid))
file = File.open(session, File::RDONLY | File::NOFOLLOW | File::NONBLOCK)
header, branch = r.send(:branch_for, file, prompt); core, _ = r.send(:core_branch, branch, root, file.stat.uid); file.close
if FAKE then core = core[0...-1] + [{"type"=>"message","id"=>"fake-stop","parentId"=>core[-2]["id"],"timestamp"=>Time.now.iso8601,"message"=>{"role"=>"assistant","content"=>[],"stopReason"=>"stop"}}, core.last] end
ev = Ace::Overseer::Molecules::EyesEvidence
identity = {"pid"=>pid, "startedAt"=>core.last.dig("data","observerEvidence","process")["startedAt"]}
now = (Time.now.to_f*1000).to_i
req = %w[project_tasks overseer_tasks worktrees coworkers hitl]
eye_index = core.rindex { |e| e["type"]=="custom" && e["customType"]==ev::ENTRY }
prefix = core[0...eye_index]
prompt_index = prefix.rindex { |e| m=e["type"]=="message" ? e["message"] : nil; m.is_a?(Hash) && m["role"]=="user" && (m["content"]==prompt || (m["content"].is_a?(Array) && m["content"].any?{ |p| p.is_a?(Hash) && p["type"]=="text" && p["text"]==prompt })) }
puts "eye_index=#{eye_index} prompt_index=#{prompt_index}"
binding_index = prefix.rindex { |e| e.is_a?(Hash) && e["type"]=="custom" && e["customType"]==ev::BINDING && e["data"].is_a?(Hash) && e["data"]["ownerCwd"]==root && e["data"]["process"]==identity }
puts "binding_index=#{binding_index} identity_match=#{core[binding_index]['data']['process'] == identity if binding_index}"
puts "snapshot_healthy fresh=#{ev.send(:snapshot_healthy?, core[eye_index], root: root, identity: identity, required_sources: req, now_ms: now, prompt_at: (Time.iso8601(core[prompt_index]['timestamp']).to_r*1000).to_i, fresh: true)}"
complete=false; core[(prompt_index+1)..eye_index].each_with_index do |entry,i|
  if entry["type"]=="custom" && entry["customType"]==ev::BINDING then puts "  binding entry at #{i}"; next end
  if entry["type"]=="custom" && entry["customType"]==ev::ENTRY then puts "  ENTRY at #{i}: complete=#{complete} healthy_nonfresh=#{ev.send(:snapshot_healthy?, entry, root: root, identity: identity, required_sources: req, now_ms: now, prompt_at: 0, fresh: false)}"; next end
  m = entry["type"]=="message" ? entry["message"] : nil
  next unless m.is_a?(Hash)
  if m["role"]=="user" then complete=false; puts "  user at #{i} -> complete=false"; next end
  next unless m["role"]=="assistant"
  puts "  assistant #{m['stopReason']} at #{i}" if m['stopReason']!='toolUse'
  if m["stopReason"]=="stop" then complete=true; next end
  puts "  RETURN FALSE at #{i} stop=#{m['stopReason']}"; break unless m["stopReason"]=="toolUse"
end
puts "final complete=#{complete}"
if FAKE then puts "EyesEvidence.ready?(fake) => #{ev.ready?(branch: core, root: root, process: {"pid"=>pid, "uid"=>1000, "started_at"=>identity["startedAt"], "host"=>"lab"}, prompt: prompt, required_sources: req, now_ms: now, expected_config: {"scope"=>"all","recipient"=>"overseer"})}" end

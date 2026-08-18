/ Phase B.1 / B.4a: parse the Phase A JSONL log into a flattened raw event
/ table, one row per individual price-level update, with data-integrity
/ safeguards run alongside the parse (not bolted on after).
/ Usage: q loader.q <path-to-jsonl> [-save <out-path>]
/ Produces global `rawEvents` (the flattened, sorted-by-(seq;subSeq) table).

cliArgs:.z.x
savePos:cliArgs?"-save";
posArgs:$[count[cliArgs]>savePos; savePos#cliArgs; cliArgs];
logPath:hsym `$$[count posArgs; first posArgs; "../phase-a-collector/data/level2.jsonl"];
saveArg:$[(savePos+1)<count cliArgs; cliArgs savePos+1; ""];

EXPECTED_ROWS:1212147

parseTS:{[s] "P"$ -1_ ssr[s;"T";"D"]}

emptyRaw:([] seq:`long$(); subSeq:`long$(); eventTime:`timestamp$();
  recvTime:`timestamp$(); side:`symbol$(); price:`float$(); size:`float$())

/ Parse+flatten one wire message. Returns a dict so we keep one function,
/ one round trip through the JSON, and no re-parsing for the integrity checks.
flattenLine:{[s]
  d:.j.k s;
  ks:key d;
  seqv:`long$d`sequence_num;
  if[not `events in ks;
     :`t`seq`kept`excludeReason!(emptyRaw;seqv;0b;`no_events_key)];
  evT:d`events;
  if[not `type in cols evT;
     :`t`seq`kept`excludeReason!(emptyRaw;seqv;0b;`no_type_field)];
  etypes:`$evT`type;
  ok:etypes in `snapshot`update;
  if[not all ok;
     -1 "  [loader] line seq=",string[seqv]," has non-conforming event type(s): ",", " sv string distinct etypes where not ok;
    ];
  evT:evT where ok;
  if[0=count evT;
     :`t`seq`kept`excludeReason!(emptyRaw;seqv;0b;`type_excluded)];
  updList:evT`updates;
  allUpd:raze updList;
  m:count allUpd;
  recv:parseTS d`timestamp;
  t:([] seq:m#seqv; subSeq:til m; eventTime:parseTS each allUpd`event_time;
    recvTime:m#recv; side:`$allUpd`side; price:"F"$allUpd`price_level;
    size:"F"$allUpd`new_quantity);
  `t`seq`kept`excludeReason!(t;seqv;1b;`ok)
  }

-1 "[loader] reading ",(1_string logPath);
lines:read0 logPath;
n:count lines;
-1 "[loader] ",string[n]," lines read; parsing + flattening...";

st:.z.T;
results:flattenLine each lines;
-1 "[loader] parse+flatten took ",string[.z.T-st];

allSeq:results@\:`seq;
keptFlags:results@\:`kept;
reasons:results@\:`excludeReason;

nExcluded:sum not keptFlags;
if[nExcluded>0;
  reasonCounts:count each group reasons where not keptFlags;
  -1 "[loader] SAFEGUARD: ",string[nExcluded]," line(s) excluded from flattening. Reasons: ",.Q.s1 reasonCounts;
 ];
-1 "[loader] SAFEGUARD: ",string[n-nExcluded]," of ",string[n]," lines contributed rows (",string[nExcluded]," excluded, expected exactly 1: the subscriptions ack)";

/ sequence-number contiguity check across ALL wire lines, kept or not
sortedSeq:asc distinct allSeq;
gaps:where 1<deltas sortedSeq;
if[count gaps;
  -1 "[loader] SAFEGUARD FAILURE: sequence gaps detected at: ",.Q.s1 sortedSeq gaps;
 ];
-1 "[loader] SAFEGUARD: sequence_num range ",string[first sortedSeq],"->",string[last sortedSeq],", ",string[count gaps]," gap(s) (expect 0)";

rawEvents:raze results@\:`t;

-1 "[loader] SAFEGUARD: row-count reconciliation: got ",string[count rawEvents]," rows, expected ",string[EXPECTED_ROWS]," -> ",string[count[rawEvents]=EXPECTED_ROWS];

nullPrice:sum null rawEvents`price;
nullSize:sum null rawEvents`size;
-1 "[loader] SAFEGUARD: null price count=",string[nullPrice],", null size count=",string[nullSize]," (expect 0 each)";

/ sort by the replay ordering key
rawEvents:`seq`subSeq xasc rawEvents;

-1 "[loader] done. rawEvents: ",string[count rawEvents]," rows.";

if[count saveArg;
  outPath:hsym `$saveArg;
  outPath set rawEvents;
  -1 "[loader] saved rawEvents to ",(1_string outPath);
 ];

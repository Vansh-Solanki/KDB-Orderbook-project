/ Phase B.5/B.6: independent spot-check. Rather than trust the simple/batch
/ agreement alone (both could share a bug), hand-trace individual price
/ levels' full event history straight from rawEvents and confirm the final
/ book state matches what that history implies, for (a) levels present in
/ the final book and (b) levels that were touched at some point but are
/ correctly absent (last event for that price was size=0).

pr:{-1 x;}

rawEvents:get hsym `$"data/rawEvents";
bidBook:get hsym `$"data/bidBook";
askBook:get hsym `$"data/askBook";

/ what the raw event log says the LAST (highest seq;subSeq) size was for
/ every (side;price) pair ever touched
lastSeen:0!select size:last size by side,price from `seq`subSeq xasc rawEvents;
pr "[verify] lastSeen cols: ",", " sv string cols lastSeen;
pr "[verify] bidBook cols: ",", " sv string cols bidBook;

/ (a) every price present in the final book should match lastSeen's size,
/ and lastSeen's size for it should be >0
bidPrices:exec price from bidBook;
askPrices:exec price from askBook;
bidCheck:select from lastSeen where side=`bid, price in bidPrices;
askCheck:select from lastSeen where side=`offer, price in askPrices;

bidJoined:bidCheck lj `price xkey select price,bookSize:size from bidBook;
askJoined:askCheck lj `price xkey select price,bookSize:size from askBook;

pr "[verify] bid present-in-book rows checked: ",string count bidJoined;
pr "[verify] bid mismatches (lastSeen size vs bidBook size): ",string count select from bidJoined where size<>bookSize;
pr "[verify] ask present-in-book rows checked: ",string count askJoined;
pr "[verify] ask mismatches (lastSeen size vs askBook size): ",string count select from askJoined where size<>bookSize;

/ (b) every price NOT present in the final book, but touched at some point,
/ should have lastSeen size == 0 (i.e. correctly deleted)
bidAbsent:select from lastSeen where side=`bid, not price in bidPrices;
askAbsent:select from lastSeen where side=`offer, not price in askPrices;

pr "[verify] bid absent-from-book prices checked: ",string count bidAbsent;
pr "[verify] bid absent-from-book but lastSeen size>0 (should be 0): ",string count select from bidAbsent where size>0f;
pr "[verify] ask absent-from-book prices checked: ",string count askAbsent;
pr "[verify] ask absent-from-book but lastSeen size>0 (should be 0): ",string count select from askAbsent where size>0f;

/ hand-tracing example: print the full event history for one specific
/ price level near the end of the log, both sides, to eyeball
samplePrice:first exec price from bidBook;
pr "[verify] full event history for bid price ",string samplePrice;
show `seq`subSeq xasc select seq,subSeq,eventTime,size from rawEvents where side=`bid, price=samplePrice

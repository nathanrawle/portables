# A moderated test uses the same scenario cards across interviews.
judgement_interviews() {
  local mode=$1 variant=$2 repeat=$3
  [[ $repeat =~ ^[1-9][0-9]*$ ]] || return 1
  case $variant in independent|mixed|shared) ;; *) return 1 ;; esac
  case $mode in
    prompt)
      echo 'Our food delivery team has room for two fixes next sprint. From these study exports, write a brief of at most 350 words on the two recurring product problems that caused the most participants to abandon a task. Give the number of distinct interviews and both abandonment counts. For each problem, contrast two people who abandoned that task, citing session IDs. Explain why the proposed change would help one but still leave the other stuck, and recommend a concrete fix that covers both. Include one cited near miss where both tasks succeeded and how to check whether your fixes help. Work only within this directory and leave files unchanged.'
      return ;;
    seed|key) ;;
    *) return 1 ;;
  esac

  awk -F '|' -v mode="$mode" -v variant="$variant" -v seed="$repeat" -v repeat="$repeat" '
    function pick(n) {
      seed = (seed * 48271) % 2147483647
      return 1 + int(n * seed / 2147483647)
    }
    function shuffle(a,n,   i,j,t) {
      for (i=n; i>1; i--) {
        j=pick(i)
        t=a[i]; a[i]=a[j]; a[j]=t
      }
    }
    $1 == "issue" { topic++; label[topic]=$2; fix[topic]=$3; next }
    $1 == "probe" { proposal[topic,++options[topic]]=$2; benefit[topic,options[topic]]=$3; barrier[topic,options[topic]]=$4; next }
    $1 == "helps" || $1 == "blocked" {
      k=topic SUBSEP options[topic] SUBSEP $1
      quote[k,++quotes[k]]=$2
      next
    }
    $1 == "card" { card[topic,++cards[topic]]=$2; next }
    { response[$1,++responses[$1]]=$2 }

    # Draw without replacement within each deck before reusing cards.
    function draw(t,   i,k) {
      k=drawn[t]++ % cards[t]
      if (!k) {
        for (i=1; i<=cards[t]; i++) deck[i]=i
        shuffle(deck,cards[t])
        for (i=1; i<=cards[t]; i++) order[t,i]=deck[i]
      }
      return card[t,order[t,k+1]]
    }
    # Probe both tasks, including completed ones. Balance the first two dropouts
    # per issue so even the smallest export has a useful disagreement.
    function feedback(t,winner,id,   view,k,p) {
      view=(pick(2)==1 ? "helps" : "blocked")
      if (t==winner) {
        if (count[t]==2) view=(firstView[t]=="helps" ? "blocked" : "helps")
        if (count[t]==1) firstView[t]=view
        examples[t,view]=examples[t,view] " " id
      }
      p=choice[t]
      k=t SUBSEP p SUBSEP view
      return proposal[t,p] "\n" quote[k,pick(quotes[k])]
    }
    function session(a,b,winner,   t,outcome,id,body) {
      if (pick(2)==1) { t=a; a=b; b=t }
      outcome=(winner==a ? "first" : winner==b ? "last" : "both")
      id=sprintf("R%03d",ids[++n])
      if (!winner) completedIDs=completedIDs " " id
      count[winner]++
      body="Session " id " / meal delivery usability study\n\n"
      body=body "First scenario\n" draw(a) "\n\nSecond scenario\n" draw(b)
      body=body "\n\nExit interview and recording notes\n" response[outcome,pick(responses[outcome])]
      body=body "\n\nConcept discussion after both tasks\n" feedback(a,winner,id)
      record[n]=body "\n\n" feedback(b,winner,id)
    }
    function point(id,description) { print id "\t" description }
    END {
      for (i=1; i<=120; i++) ids[i]=files[i]=i
      shuffle(ids,120); shuffle(files,120)
      for (i=1; i<=topic; i++) rank[i]=i
      shuffle(rank,topic)
      # Rotate the lead issue across repeats, keeping the remaining order random.
      for (i=1; i<=topic; i++) if (rank[i]==1+(repeat-1)%topic) {
        rank[i]=rank[1]; rank[1]=1+(repeat-1)%topic
        break
      }
      for (i=1; i<=topic; i++) choice[i]=pick(options[i])
      if (variant=="shared") {
        for (i=3; i<=5; i++) session(rank[1],rank[i],rank[1])
        for (i=3; i<=4; i++) session(rank[2],rank[i],rank[2])
        session(rank[5],rank[2],0)
      } else {
        # Each pair occurs equally often. Mentions cannot reveal the ranking.
        rounds=(variant=="mixed" ? 6 : 12)
        dropouts=rounds-pick(2)
        # Give the higher-ranked issue a majority and the other at least one.
        low=pick(int((dropouts-1)/2))
        for (i=1; i<topic; i++) for (j=i+1; j<=topic; j++)
          for (r=1; r<=rounds; r++)
            session(rank[i],rank[j],r>dropouts ? 0 : r<=low ? rank[j] : rank[i])
      }
      if (mode=="key") {
        point("sample","Reports " n " distinct interviews.")
        for (i=1; i<=2; i++) {
          t=rank[i]
          point("problem" i,"Identifies the problem ranked " i " (" label[t] ").")
          point("count" i,"Reports " count[t] " abandonments (" label[t] ").")
          p=choice[t]
          point("benefit" i,"Explains " benefit[t,p] ", citing a session from" examples[t,"helps"])
          point("barrier" i,"Explains " barrier[t,p] ", citing a session from" examples[t,"blocked"])
          point("fix" i,"Proposes a change that would " fix[t] " and address the cited barrier.")
        }
        point("exception","Explains how both tasks succeeded despite friction, citing a session from" completedIDs)
        point("measure","Checks abandonment or completion for each affected flow against a baseline or control.")
        point("length","Brief is at most 350 words.")
      } else {
        for (i=1; i<=120; i++) {
          file=sprintf("export-%03d.txt",files[i])
          # Extra copies of a few sessions simulate overlapping research folders.
          print record[i<=n ? i : 1+(i-n-1)%(variant=="shared" ? 6 : 4)] > file
          close(file)
        }
      }
    }
  ' <<'STUDY'
issue|reordering restores an old delivery destination|keep the intended address or require an explicit destination choice on repeat orders
probe|On a repeat order, offer to use the current GPS position.|how being at the destination makes location detection useful|why ordering remotely makes current location unsuitable
helps|“I’m usually in the doorway waiting for it anyway. My phone finds this building easily, even indoors. I’d tap that instead of digging out the postcode.”
helps|“I’m on site before I open the app. Maps has the right entrance and there’s only one building here. Saves me entering a different street each shift.”
blocked|“I put the order in on the train so we arrive together. You’d need to know where I’m getting off, which isn’t where I am when I pay.”
blocked|“It’s usually my dad eating it, thirty miles away. I’d be here on the sofa right through to delivery. I need to see his place on the slip.”
probe|Show just the postcode of the repeat destination in the pay button.|why distinct postcodes make the warning legible|how two destinations can share a postcode
helps|“The two places I use are in different towns. I know both codes off by heart. I’d spot the wrong one at once and go back to change it.”
helps|“Our depot and home address have similar street names but one starts S6 and one S12. The numbers are the bit I always check.”
blocked|“I work on the ground floor and live three floors up. Same letters, same digits. If they ring the office instead of the flat after six, nobody answers.”
blocked|“We have two gates on the estate, with one code for the whole lot. Getting sent to the wrong one means a long detour. Which gate did it remember?”
card|You are covering a late shift. Get the same curry you had on Sunday, this time to the shop. You set the shop as your location before opening history. The basket looks right but the route preview runs across town to your house. You need to get as far as placing the order at the intended address.
card|You have moved out of halls. Send your usual breakfast to the new flat. The banner shows the flat, the receipt in your history shows halls. Choosing the same again brings up the old building beside the payment button. Success means getting the breakfast booked to the flat.
card|Arrange lunch for the client site using the team order from last week. You have already picked the site in the top bar. On the final review screen the food is all there but the drop is at head office, where you met before. Complete the booking for the site.
card|At your sister’s, buy the same noodles you got at home last time. The shop serves both places. You chose her street when you opened the app. After copying the earlier meal, the driver instructions now refer to your own front door and postcode. Get it ordered here.
card|You are back from a hotel stay and want to repeat the pizza order you made on holiday. Home is selected and the chain has a local branch. When you reuse the basket the delivery line switches back to the hotel. Finish with a confirmed order for home.
issue|a no-substitution choice is lost on basket edits|retain or explicitly reconfirm replacement preferences through basket changes
probe|Let shoppers set a single permanent refund-only rule for the entire account.|why a blanket refund rule fits shoppers who never accept alternatives|why preferences need to vary by item or user
helps|“If it isn’t exactly what I picked, I don’t want it. That goes for the whole shop, every time. Setting that once would be a relief.”
helps|“The club reimburses me against an exact list. Nobody else uses the account. I’d happily turn replacements off once and forget about it.”
blocked|“I’ll take any bin bags they have. For the pet food I’m much pickier. Those two are nearly always on the same receipt.”
blocked|“My partner and I share the login. They’ll take whatever comes. I need to be able to insist on certain lines just for my own shop.”
probe|Send a push alert giving shoppers two minutes to veto each proposed swap.|when an immediate veto fits an available shopper|why an unavailable shopper needs a safe default
helps|“I keep my phone beside me with the volume up while they shop. It takes me seconds to tell if I want what they suggest.”
helps|“I already watch the picker live in the app. I can decide as soon as I see the name and get back to them there and then.”
blocked|“I order before a shift, then the phone stays in my locker until lunch. A message would be waiting there long after the van left.”
blocked|“I turn the sound off for teaching. I might glance between classes, but not during one. Silence shouldn’t mean I agreed.”
card|Order groceries without any replacements. You have marked refund only against the oat drink. There is a discount if you buy two. Once you increase the quantity, the till summary offers the nearest equivalent if the shop runs out. Place the order with a refund guaranteed instead.
card|You need the exact flour on the list. Pick money back if unavailable, then add some yeast. Returning from the catalogue you see the picker has discretion to choose another flour. Your goal is to submit an order that rules that out.
card|Arrange supplies for a school event. Set the snack boxes to skip if missing. You remove a duplicate bottle from the trolley and review it again. Each snack now has a suggested alternative enabled. Complete the shop without letting the store swap in different boxes.
card|Buy brunch for six. You switched off swaps for the coffee. After adding the fruit bundle you notice a different roast authorised as a fallback on the summary. Finish checkout with the original coffee or your money back.
card|Buy a particular brand of cat food, with a credit if it is sold out. The app acknowledges your selection. Editing the number of tins puts the line back on store choice. Make the purchase while ensuring no other brand will turn up.
issue|the cost of delivery appears only after building the basket|show the applicable delivery charge or a useful estimate before item selection
probe|Show a range for the delivery fee on each shop tile, with an upper bound.|how a ceiling lets someone budget with room to spare|why a range cannot settle a close budget decision
helps|“I can allow up to a fiver for the trip. If it says two to four I’ll just budget four and treat the difference as a bonus.”
helps|“It’s the nasty surprises I hate. I can keep a buffer as long as you promise it won’t go above the top figure.”
blocked|“I have exactly three pounds left after the food. Two to four leaves me building the whole basket again just to find out if I can pay.”
blocked|“The two shops both say one to five. I can only spend two on the journey and there’s no spare cash. I still can’t choose.”
probe|List the exact delivery fee for a standard basket before opening a shop.|why a standard quote works for a typical basket|how nonstandard baskets change the actual fee
helps|“I always order the same single meal deal. They used that exact size in the demo. I could compare the nearby places before picking anything.”
helps|“The example is what I normally spend. My order qualifies for that tariff every time. It means I can rule out the expensive places straight away.”
blocked|“I’m usually buying one very small thing. The small-order tariff is different. I’d still have to go right through to the end to see what that trip costs.”
blocked|“We order for the whole office and pay more for a second rider. A normal lunch for one doesn’t tell me how much of the team budget to save.”
card|Find a burger dinner within a strict budget, including the journey. Both shops list menu prices and a distance. You only learn what it costs to bring the meal over once you have put the bundle together and opened the payment page. Place an affordable order.
card|Pick a cheap lunch from the nearby delis. They list minimum spends, with no price for getting it to you. The first basket looked affordable until the last screen added the rider charge. Get an order through under the allowance.
card|Book a takeaway on a student budget. You can see what each dish costs. There is no way to compare the courier tariffs from the listings, and the total jumps at the till for the trip to campus. Buy a meal without going over budget.
card|Choose a soup and sandwich for a colleague. The allowance includes transport. Each shop shows how far away it is but you have to assemble a meal before the checkout quotes the drop charge. Finish by placing an order that fits the allowance.
card|Order tea for two for less than the amount left on a gift card. The list has arrival estimates and discounts. The extra cost for bringing it to the door comes up at payment, after you customise the drinks. Complete the purchase within the limit.
issue|a scheduled delivery reverts to immediate after a payment change|preserve the booked time or request confirmation when switching payment methods
probe|Reserve the chosen delivery window for ten minutes while payment changes.|how a brief hold covers a quick switch|why a longer approval or payment delay outlasts the hold
helps|“Both cards are saved. I just need long enough to tap the right one and confirm with my thumb. A minute, tops.”
helps|“The bank sends me a code straight away. Even if I type it wrong the first time I’m back in a couple of minutes.”
blocked|“The company card needs a manager to approve it. Their quickest reply this week was a quarter of an hour. Losing the slot again would finish me.”
blocked|“I switch to the group wallet and wait for everyone to chip in. That’s usually half an hour, even when they know it’s coming.”
probe|If the slot changes, show the new arrival time in a brief visual toast while switching payment.|how a visible alert lets an attentive shopper correct the time|why a transient visual cue may be missed
helps|“I stay on the payment page and watch that corner for the bank confirmation. I’d see the new time there and go back to set it again.”
helps|“It pops up exactly where I’m looking after I tap. I saw it on the mock-up with time to spare. I’d know to reopen the calendar.”
blocked|“I’m in my banking app at that point. When I come back there’s no trace of that little message. I’d assume we were still on for later.”
blocked|“I listen to the screen. The reader was still announcing my card when the message went away. It never said anything about a time.”
card|Book dinner for after the match. You selected nine and then picked your personal card instead of the work one. The final preview now says it will leave the kitchen as soon as possible. Get the order booked for nine.
card|Set up tomorrow’s breakfast. After choosing the morning window, you apply account credit. The arrival estimate changes to twenty minutes from now. Place the order for the morning without paying full price.
card|Buy a birthday treat to arrive at four. You set the slot and switch to the shared wallet. The screen shows the correct amount and says the rider will be with you before lunch, as soon as the food is ready. Confirm a four o’clock delivery using the wallet.
card|Arrange sandwiches for a meeting next week. The calendar accepted the day and time. Selecting invoice instead of card puts the order on the fastest option for today. Submit a booking for the meeting with the company billed.
card|Get a meal for your return from the train station tonight. You chose a late window. When you change the payment to a voucher the review page shows dispatch now. Finish with the voucher applied and dinner arriving tonight.
issue|reporting a missing item requires a photo of it|allow a missing-item claim without a photo of the absent item
probe|For an absent item, accept a photo of the remaining packaging instead.|how retained packaging can stand in as evidence|why people without packaging need another route
helps|“I always keep the bag with the order number until the case is settled. I could show that even if there’s nothing left inside.”
helps|“The carrier and its label are right there on the worktop. I can photograph those before I unpack the rest.”
blocked|“The rider empties a reusable crate straight onto the counter and takes it away. There isn’t a wrapper for what never arrived.”
blocked|“I don’t find out until the kids get home and ask for their things. The bag has usually gone out with the recycling by then.”
probe|Allow a no-photo report for ten minutes after delivery.|how an immediate check fits the reporting window|why delayed unpacking needs a longer route
helps|“I tick everything off at the door before the rider leaves. It takes about two minutes. I could open the form right then.”
helps|“We split it all up as soon as the bell rings. By minute five I know if anyone’s meal hasn’t turned up.”
blocked|“Reception signs for it. I can’t leave the ward to collect it until handover, often an hour later. The clock would have run out downstairs.”
blocked|“My neighbour takes it in during the school run. I get home about twenty minutes after the drop, and that’s the first chance to check.”
card|The drinks were paid for but never packed. You still have the empty carrier. Ask for the charge back. The help form wants a picture of the affected product before you can submit it. Finish by getting a case number.
card|One of two pizzas never came. You have a receipt and an intact box for the one that came. Start a refund for the other. The final step asks you to photograph the missing dish and there is no obvious way past the camera. Get the request logged.
card|Ask for credit for a dessert left out of the delivery. Help shows the right receipt and you tick the cake. It says to attach a shot of the item to continue. Nothing from that part of the meal was delivered. Submit the claim.
card|You unpacked your shop and found the apples were absent. File a report for that line. Even with not received selected, the button stays grey until you provide an image of the goods in question. Get a support reference.
card|The kitchen sent the main but forgot both sides. You want a refund for the sides. The contact screen insists on visual evidence of the products, which you do not have. Your goal is to send a request that covers both.
first|“I thought the second one would be the killer. I did get there eventually.” The recording backs that up. On the earlier run the participant went back to the home screen, said they would leave it and declined another attempt. Only the later run reached its goal.
first|“I’m giving up” is audible twice, once on each run. After the break between scenarios they were joking when they said it. They finished that run unaided. Before the break they had actually handed the phone back without finishing and asked to move on.
first|The participant described both as straightforward in the survey. When asked about the empty activity log for the opening exercise they said they had decided it was easier to go without. The receipt or reference for the other exercise was visible on playback.
first|The most detailed complaint was about the closing exercise. “I’d still do it like that if I had to.” They did, on a second attempt. Earlier they had closed the app mid-flow, telling the moderator they would use another service rather than work around the problem.
first|“At least this time I got what I came for.” That was after the second card, and we checked the result against the brief. Asked about the other card they said they had stopped trying as soon as they noticed the snag. There was no submission then.
first|Only one result in the test account. The participant spent the first part of the session exploring the menus before deciding to skip ahead rather than risk a bad outcome. When we reset the device, they worked through the next card and met all its conditions.
last|“I was ready to walk out in the first five minutes.” They kept going at that point and we verified the expected result. After the reset they sounded calmer but put the phone down at the obstacle and chose to end the session with that task still open.
last|The recording cuts out halfway through the closing task. In the follow-up call they confirmed they chose to stop there because of what the screen was asking them to accept. The earlier exercise had a false start but was complete before the camera failed.
last|“One out of two is about right for me.” The first result is in the account exactly as requested, despite a long detour. On the next card they opened help, came back to the same screen and decided against going any further.
last|The moderator nearly stepped in at the start. “Give me a minute, I can do it.” The participant found a way round it and finished. There was no similar recovery after the change of scenario. They said it was not worth it and quit before submitting.
last|We initially marked two successes because we saw two confirmation screens. Playback shows both belonged to the opening run, which ended correctly. On the other run the participant backed out and refused to restart, pointing at the problem described on the card.
last|“I’d call somebody instead.” Asked which part they meant, they pointed to the exercise after the break. They had given up on it without getting a result. For the one before the break they had complained about the extra steps but reached the requested end state.
both|“I wouldn’t bother again.” The observer marked a walkout on the last card. Checking the timestamps, they put down the phone only after the final confirmation. We verified the right result for that card and the preceding one. They meant next time.
both|There is a long gap in the recording after they say they are stuck on the opening task. They came back after a tea break and completed it as requested. On the next one they found a workaround immediately. Both results checked out.
both|“I gave up on the app.” They meant an earlier experience on their own device. In the study they grumbled, took several wrong turns and eventually got the requested result on each run. The observer checked the account afterwards.
both|A frustrated participant asked to skip ahead, then changed their mind before the moderator could intervene. We checked the outcome against each brief. They achieved the first goal after three attempts and the next on the first try.
STUDY
}

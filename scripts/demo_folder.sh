#!/bin/bash
set -e
d="${1:-/tmp/petal-tour}"
rm -rf "$d"
mkdir -p "$d"
t=$(mktemp -d)
mk() {
  printf "%b" "$2" > "$t/x.txt"
  cupsfilter -i text/plain -m application/pdf "$t/x.txt" > "$d/$1" 2>/dev/null
}
mk "scan0001.pdf" "ALL NIPPON AIRWAYS\nBOARDING PASS\n\nPassenger: SINGH/YOUVAL\nFlight: NH 838  Delhi (DEL) to Tokyo Haneda (HND)\nDate: 2026-11-02  Boarding 21:05  Gate 14  Seat 32A\nBooking reference: K7Q2LM\n"
mk "Document (3).pdf" "Western Power Distribution\nElectricity Bill\n\nAccount number: 4410 2291 8830\nBilling period: 1 Oct 2026 to 31 Oct 2026\nAmount due: \$62.40\nDue date: 2026-11-20\n"
mk "download.pdf" "HDFC BANK\nAccount Statement\n\nStatement period: 01-09-2026 to 30-09-2026\nAccount: XXXX4421\nOpening balance: Rs 84,210.00\nClosing balance: Rs 91,640.50\n"
mk "invoice_final_v2.pdf" "INVOICE #INV-2026-0412\n\nFrom: Pixel Studio LLP\nTo: Youval Singh\nDate: 2026-10-14\nDescription: Logo design and brand kit\nTotal: Rs 18,000.00\nPayment due: 2026-10-28\n"
mk "receipt.pdf" "AMAZON.IN\nOrder receipt\n\nOrder #402-8812937-1182\nOrder date: 2026-10-05\nItem: Logitech MX Keys keyboard\nGrand total: Rs 9,495.00\nPaid by UPI\n"
mk "receipt (1).pdf" "UBER\nTrip receipt\n\nDate: 2026-10-21\nFrom: Connaught Place To: Indira Gandhi International Airport\nTotal: Rs 642.00\n"
mk "Untitled.pdf" "Lease Agreement\n\nThis rental agreement is made on 2026-04-01 between\nLandlord: R. Mehta and Tenant: Youval Singh\nProperty: Flat 12B, Sector 18, Noida\nMonthly rent: Rs 22,000\nTerm: 11 months\n"
mk "scan0002.pdf" "Government of India\nIncome Tax Department\nForm 16  Assessment Year 2026-27\nEmployee: Youval Singh\nGross salary: Rs 10,00,000\n"
mk "hotel.pdf" "Hotel Gracery Shinjuku\nBooking confirmation\n\nGuest: Youval Singh\nCheck-in: 2026-11-03  Check-out: 2026-11-07\nTokyo, Japan\nTotal: JPY 78,400\n"
mk "lecture-notes.pdf" "CS 401 Distributed Systems\nLecture 7: Consensus and Raft\n\nLeader election, log replication, safety.\nRead chapter 9 before Thursday.\n"
printf "Groceries\n- milk\n- eggs\n- coffee beans\n" > "$d/note.txt"
printf "date,merchant,amount\n2026-10-02,Swiggy,412\n2026-10-03,Zomato,388\n" > "$d/export (2).csv"
printf "# Trip ideas\nKyoto in spring, Hokkaido in winter.\n" > "$d/New Text Document.md"
rm -rf "$t"
echo "$d"

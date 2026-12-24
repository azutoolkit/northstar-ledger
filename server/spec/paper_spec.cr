require "./spec_helper"
require "../src/work/invoice_pdf"

module Northstar::Specs
  private def self.paper(items = 3, **changes) : Paper
    Books.view(Company.new.org_id) do |books|
      invoice = books.open_invoices.find!(&.due.> 0)
      invoice = invoice.copy_with(items: Array.new(items) { |index| InvoiceItem.new(description: "Whole bean, bag #{index}", quantity: 2, unit_price: 1_850_i64) })
      Paper.of(books, invoice).copy_with(**changes)
    end
  end

  # What a reader finds in the file. Skipped where the tool is missing.
  private def self.read(pdf : Bytes) : String
    file = File.tempfile("invoice", ".pdf", &.write(pdf))
    output = IO::Memory.new
    errors = IO::Memory.new
    Process.run("pdftotext", ["-layout", file.path, "-"], output: output, error: errors).success?.should be_true
    errors.to_s.should be_empty
    output.to_s
  ensure
    file.try(&.delete)
  end

  describe Work::InvoicePdf do
    it "keeps every letter of a name, whatever it is made of" do
      pending! "pdftotext is not installed" unless Process.find_executable("pdftotext")
      # The last one is an e with an accent of its own.
      name = "Żółć & Sønner Größe Ñandú Кафе Cafe\u{301}"
      text = read(Work::InvoicePdf.write(paper(company: name, customer: "Ağaoğlu Işık", customer_address: "Østergade 5\nTromsø"), nil))
      text.should contain("Żółć & Sønner Größe Ñandú Кафе Café")
      text.should contain("Ağaoğlu Işık")
      text.should contain("Tromsø")
    end

    it "goes on over the page, with every item once" do
      pending! "pdftotext is not installed" unless Process.find_executable("pdftotext")
      long = "word " * 900
      text = read(Work::InvoicePdf.write(paper(50, instructions: "Pay to account 12"), nil))
      50.times { |index| text.scan(/bag #{index}\b/).size.should eq 1 }
      text.should contain("Page 1 of 3")
      text.should contain("Pay to account 12")
      items = [InvoiceItem.new(description: long, quantity: 1, unit_price: 1_i64)]
      read(Work::InvoicePdf.write(paper.copy_with(items: items), nil)).scan("word").size.should eq 900
    end

    it "asks for nothing once there is nothing to pay" do
      pending! "pdftotext is not installed" unless Process.find_executable("pdftotext")
      read(Work::InvoicePdf.write(paper(due: 0_i64), nil)).should_not contain("How to pay")
      read(Work::InvoicePdf.write(paper(due: 0_i64, state: InvoiceState::VOID), nil)).should contain("Void")
    end
  end
end

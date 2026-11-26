// Seeds a small, deterministic demo dataset for the SalesPulse AI app.
// Run with: sf apex run --file scripts/seed-demo-data.apex --target-org <alias>
//
// The script is idempotent: it exits early if the demo accounts already exist.

List<Account> existing = [
    SELECT Id
    FROM Account
    WHERE Name LIKE 'SalesPulse Demo%'
    WITH USER_MODE
    LIMIT 1
];

if (!existing.isEmpty()) {
    System.debug('SalesPulse demo data already exists. Nothing to seed.');
} else {
    SalesPulse_Settings__c settings = SalesPulse_Settings__c.getInstance();
    if (settings == null) {
        settings = new SalesPulse_Settings__c();
    }
    settings.SetupOwnerId = UserInfo.getOrganizationId();
    settings.ML_Service_Enabled__c = false;
    settings.Auto_Scoring_on_Lead_Change__c = true;
    settings.Follow_Up_SLA_Hours__c = 24;
    settings.Hot_Lead_Threshold__c = 70;
    settings.Warm_Lead_Threshold__c = 40;
    settings.Forecast_Lookback_Months__c = 12;
    Database.upsert(settings, false);

    List<Account> accounts = new List<Account>{
        new Account(Name = 'SalesPulse Demo - Northwind Labs', Industry = 'Technology', Type = 'Customer', Website = 'https://northwind.example.com', Phone = '415-555-0101', BillingCity = 'San Francisco', BillingState = 'CA', BillingCountry = 'United States', NumberOfEmployees = 850, AnnualRevenue = 42000000, Customer_Since__c = Date.today().addYears(-2)),
        new Account(Name = 'SalesPulse Demo - Harbor Financial', Industry = 'Financial Services', Type = 'Customer', Website = 'https://harbor.example.com', Phone = '212-555-0144', BillingCity = 'New York', BillingState = 'NY', BillingCountry = 'United States', NumberOfEmployees = 3200, AnnualRevenue = 310000000, Customer_Since__c = Date.today().addYears(-4)),
        new Account(Name = 'SalesPulse Demo - Greenline Health', Industry = 'Healthcare', Type = 'Prospect', Website = 'https://greenline.example.com', Phone = '617-555-0198', BillingCity = 'Boston', BillingState = 'MA', BillingCountry = 'United States', NumberOfEmployees = 640, AnnualRevenue = 78000000),
        new Account(Name = 'SalesPulse Demo - Atlas Manufacturing', Industry = 'Manufacturing', Type = 'Prospect', Website = 'https://atlas.example.com', Phone = '312-555-0122', BillingCity = 'Chicago', BillingState = 'IL', BillingCountry = 'United States', NumberOfEmployees = 1500, AnnualRevenue = 145000000),
        new Account(Name = 'SalesPulse Demo - Cobalt Retail', Industry = 'Retail', Type = 'Customer', Website = 'https://cobalt.example.com', Phone = '206-555-0177', BillingCity = 'Seattle', BillingState = 'WA', BillingCountry = 'United States', NumberOfEmployees = 240, AnnualRevenue = 26000000, Customer_Since__c = Date.today().addMonths(-10))
    };
    insert accounts;

    List<Lead> leads = new List<Lead>{
        new Lead(FirstName = 'Avery', LastName = 'Chen', Company = 'Northwind Labs', Email = 'avery.chen@northwind.example.com', Phone = '415-555-0101', Title = 'VP Sales', Status = 'Qualified', LeadSource = 'Web', Industry = 'Technology', Rating = 'Hot', Country = 'United States', NumberOfEmployees = 850, AnnualRevenue = 42000000, Website_Visits__c = 24, Email_Opens__c = 18, Days_Since_Last_Activity__c = 1),
        new Lead(FirstName = 'Morgan', LastName = 'Patel', Company = 'Harbor Financial', Email = 'morgan.patel@harbor.example.com', Phone = '212-555-0144', Title = 'Director of Operations', Status = 'Working - Contacted', LeadSource = 'Referral', Industry = 'Financial Services', Rating = 'Hot', Country = 'United States', NumberOfEmployees = 3200, AnnualRevenue = 310000000, Website_Visits__c = 16, Email_Opens__c = 12, Days_Since_Last_Activity__c = 2),
        new Lead(FirstName = 'Riley', LastName = 'Nguyen', Company = 'Greenline Health', Email = 'riley.nguyen@greenline.example.com', Phone = '617-555-0198', Title = 'Marketing Manager', Status = 'Nurturing', LeadSource = 'Event', Industry = 'Healthcare', Rating = 'Warm', Country = 'United States', NumberOfEmployees = 640, AnnualRevenue = 78000000, Website_Visits__c = 8, Email_Opens__c = 5, Days_Since_Last_Activity__c = 9),
        new Lead(FirstName = 'Jordan', LastName = 'Brooks', Company = 'Atlas Manufacturing', Email = 'jordan.brooks@atlas.example.com', Phone = '312-555-0122', Title = 'CEO', Status = 'New', LeadSource = 'Partner', Industry = 'Manufacturing', Rating = 'Warm', Country = 'United States', NumberOfEmployees = 1500, AnnualRevenue = 145000000, Website_Visits__c = 11, Email_Opens__c = 4, Days_Since_Last_Activity__c = 14),
        new Lead(FirstName = 'Casey', LastName = 'Rivera', Company = 'Cobalt Retail', Email = 'casey.rivera@cobalt.example.com', Phone = '206-555-0177', Title = 'Sales Manager', Status = 'Working - Contacted', LeadSource = 'Advertisement', Industry = 'Retail', Rating = 'Warm', Country = 'United States', NumberOfEmployees = 240, AnnualRevenue = 26000000, Website_Visits__c = 5, Email_Opens__c = 3, Days_Since_Last_Activity__c = 21),
        new Lead(FirstName = 'Taylor', LastName = 'Kim', Company = 'Summit Logistics', Email = 'taylor.kim@summit.example.com', Phone = '303-555-0188', Title = 'Individual Contributor', Status = 'Unqualified', LeadSource = 'Cold Call', Industry = 'Other', Rating = 'Cold', Country = 'United States', NumberOfEmployees = 18, AnnualRevenue = 900000, Website_Visits__c = 0, Email_Opens__c = 0, Days_Since_Last_Activity__c = 120),
        new Lead(FirstName = 'Drew', LastName = 'Morgan', Company = 'Beacon Education', Email = 'drew.morgan@beacon.example.com', Phone = '512-555-0166', Title = 'Head of Partnerships', Status = 'New', LeadSource = 'Web', Industry = 'Education', Rating = 'Hot', Country = 'Canada', NumberOfEmployees = 420, AnnualRevenue = 33000000, Website_Visits__c = 19, Email_Opens__c = 14, Days_Since_Last_Activity__c = 3),
        new Lead(FirstName = 'Skyler', LastName = 'Wright', Company = 'Orbit Media', Email = 'skyler.wright@orbit.example.com', Phone = '646-555-0133', Title = 'Marketing Manager', Status = 'Nurturing', LeadSource = 'Web', Industry = 'Technology', Rating = 'Warm', Country = 'United States', NumberOfEmployees = 95, AnnualRevenue = 12000000, Website_Visits__c = 13, Email_Opens__c = 9, Days_Since_Last_Activity__c = 6),
        new Lead(FirstName = 'Reese', LastName = 'Johnson', Company = 'Pioneer Energy', Email = 'reese.johnson@pioneer.example.com', Phone = '713-555-0150', Title = 'VP Operations', Status = 'Qualified', LeadSource = 'Referral', Industry = 'Other', Rating = 'Hot', Country = 'United States', NumberOfEmployees = 2100, AnnualRevenue = 190000000, Website_Visits__c = 21, Email_Opens__c = 17, Days_Since_Last_Activity__c = 1),
        new Lead(FirstName = 'Quinn', LastName = 'Davis', Company = 'Lakeside Software', Email = 'quinn.davis@lakeside.example.com', Phone = '608-555-0119', Title = 'CEO', Status = 'New', LeadSource = 'Web', Industry = 'Technology', Rating = 'Warm', Country = 'United States', NumberOfEmployees = 60, AnnualRevenue = 8000000, Website_Visits__c = 7, Email_Opens__c = 4, Days_Since_Last_Activity__c = 11),
        new Lead(FirstName = 'Emerson', LastName = 'Clark', Company = 'Redwood Realty', Email = 'emerson.clark@redwood.example.com', Phone = '503-555-0181', Title = 'Operations Director', Status = 'Working - Contacted', LeadSource = 'Event', Industry = 'Other', Rating = 'Warm', Country = 'United States', NumberOfEmployees = 130, AnnualRevenue = 18000000, Website_Visits__c = 6, Email_Opens__c = 2, Days_Since_Last_Activity__c = 17),
        new Lead(FirstName = 'Hayden', LastName = 'Lopez', Company = 'Vertex Analytics', Email = 'hayden.lopez@vertex.example.com', Phone = '408-555-0174', Title = 'Sales Manager', Status = 'Nurturing', LeadSource = 'Partner', Industry = 'Technology', Rating = 'Cold', Country = 'Mexico', NumberOfEmployees = 75, AnnualRevenue = 9500000, Website_Visits__c = 2, Email_Opens__c = 1, Days_Since_Last_Activity__c = 45)
    };
    insert leads;

    Date today = Date.today();
    List<Opportunity> opportunities = new List<Opportunity>{
        new Opportunity(Name = 'Northwind Labs - Platform Expansion', AccountId = accounts[0].Id, StageName = 'Proposal/Price Quote', CloseDate = today.addDays(21), Amount = 155000, Probability = 65, LeadSource = 'Web'),
        new Opportunity(Name = 'Northwind Labs - Data Add-on', AccountId = accounts[0].Id, StageName = 'Closed Won', CloseDate = today.addDays(-40), Amount = 62000, LeadSource = 'Web'),
        new Opportunity(Name = 'Harbor Financial - Compliance Suite', AccountId = accounts[1].Id, StageName = 'Negotiation/Review', CloseDate = today.addDays(12), Amount = 420000, Probability = 80, LeadSource = 'Referral'),
        new Opportunity(Name = 'Harbor Financial - Analytics Renewal', AccountId = accounts[1].Id, StageName = 'Closed Won', CloseDate = today.addDays(-75), Amount = 280000, LeadSource = 'Referral'),
        new Opportunity(Name = 'Greenline Health - Patient Portal', AccountId = accounts[2].Id, StageName = 'Value Proposition', CloseDate = today.addDays(45), Amount = 190000, Probability = 45, LeadSource = 'Event'),
        new Opportunity(Name = 'Atlas Manufacturing - Factory Insights', AccountId = accounts[3].Id, StageName = 'Id. Decision Makers', CloseDate = today.addDays(60), Amount = 310000, Probability = 30, LeadSource = 'Partner'),
        new Opportunity(Name = 'Cobalt Retail - Store Analytics', AccountId = accounts[4].Id, StageName = 'Closed Won', CloseDate = today.addDays(-18), Amount = 88000, LeadSource = 'Advertisement'),
        new Opportunity(Name = 'Cobalt Retail - Loyalty Upgrade', AccountId = accounts[4].Id, StageName = 'Qualification', CloseDate = today.addDays(90), Amount = 54000, Probability = 20, LeadSource = 'Advertisement'),
        new Opportunity(Name = 'Northwind Labs - Support Renewal', AccountId = accounts[0].Id, StageName = 'Closed Lost', CloseDate = today.addDays(-95), Amount = 34000, LeadSource = 'Web')
    };
    insert opportunities;

    FollowUpService.ensureFollowUps(
        new List<Lead>{ leads[0], leads[1], leads[6], leads[8] },
        'Demo follow-up seeded by SalesPulse AI',
        'Phone',
        24,
        'Call the primary contact and confirm next steps.',
        true
    );

    System.debug('Seeded ' + accounts.size() + ' accounts, ' + leads.size() + ' leads, ' + opportunities.size() + ' opportunities and 4 follow-ups.');
}

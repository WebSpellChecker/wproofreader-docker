my $nginxConf = '/etc/nginx/conf.d/wscservice.conf';
my $isDatabaseProvider = lc($ENV{'WPR_ENABLE_DATABASE_PROVIDER'} // '') eq 'true';

configureNginx();
configureNginxConfig();

sub configureNginx
{
	my $nginxPort = $ENV{'WPR_WEB_SERVER_PORT'};
	my $nginxSSLPort = $ENV{'WPR_WEB_SERVER_SSL_PORT'};

	my $protocol = $ENV{'WPR_PROTOCOL'};

	if (-e $nginxConf)
	{
		if ($protocol eq "2") # using http protocol
		{	
			replaceFileContent('listen \d*;', "listen $nginxPort default_server;", $nginxConf);
			replaceFileContent('listen \d* ssl;', "listen $nginxPort default_server;", $nginxConf);
			replaceFileContent('listen \\[::]:\d*;', "listen \[::]:$nginxPort default_server;", $nginxConf);
			replaceFileContent('listen \\[::]:\d* ssl;', "listen \[::]:$nginxPort default_server;", $nginxConf);
			
			print "Container started on HTTP protocol.\n";
		}
		else # using https protocol
		{
			replaceFileContent('listen \d*;', "listen $nginxSSLPort ssl default_server;", $nginxConf);
			replaceFileContent('listen \d* ssl;', "listen $nginxSSLPort ssl default_server;", $nginxConf);
			replaceFileContent('listen \\[::]:\d*;', "listen \[::]:$nginxSSLPort ssl default_server;", $nginxConf);
			replaceFileContent('listen \\[::]:\d* ssl;', "listen \[::]:$nginxSSLPort ssl default_server;", $nginxConf);
			
			enableSSL();
			
			print "Container started on HTTPS protocol.\n";
		}
	}
}

sub configureNginxConfig
{
	my $nginxMainConf = '/etc/nginx/nginx.conf';
	if (-e $nginxMainConf)
	{
		# Make separate directory for nginx pid
		replaceFileContent('pid .*;', 'pid /run/nginx/nginx.pid;', $nginxMainConf);
		
		# Disable access log
		replaceFileContent('access_log .*;', 'access_log off;', $nginxMainConf);
		
		# Remove the default server from the main config. Its length differs between NGINX packages
		# (15 lines inside on RHEL 9, 7 on RHEL 10), so match up to its closing brace.
		replaceFileContent('(?ms)^    server \{\n.*?^    \}\n', '', $nginxMainConf);
		
		# Remove default nginx user from config
		replaceFileContent('user\ [a-z0-9\-\_\.]+;\n', '', $nginxMainConf);
	}
	
	my $virtual_dir = $ENV{'WPR_VIRTUAL_DIR'};
	my $is_root_path = ($virtual_dir eq '/' || $virtual_dir eq '');

	if (-e $nginxConf)
	{
		# Normalize virtual_dir: remove leading/trailing slashes
		$virtual_dir =~ s/^\///;
		$virtual_dir =~ s/\/$//;

		my $vdir = $is_root_path ? '' : '/' . $virtual_dir;

		# Change virtual dir inside NGINX config
		my $main_location = $is_root_path ? '/' : $vdir;
		replaceFileContent('location \/.*? {', "location $main_location {", $nginxConf);
		if ($isDatabaseProvider)
		{
			# Samples are not operable with the database provider enabled.
			# A block commented out by the installer is left as is
			replaceFileContent('(?m)^[ \t]*location [^\n{]*\/samples[ \t]*\{[^{}]*\}[ \t]*\n', '', $nginxConf);
		}
		else
		{
			replaceFileContent('location \/.*?/samples {', "location ${vdir}/samples {", $nginxConf);
		}
		replaceFileContent('location \/.*?/wscbundle/ {', "location ${vdir}/wscbundle/ {", $nginxConf);
		replaceFileContent('location \/.*?/api {', "location ${vdir}/api {", $nginxConf);
	}
}

sub enableSSL
{
	my $nginxConf = '/etc/nginx/conf.d/wscservice.conf';

	my $certDir = $ENV{'WPR_CERT_DIR'};
	my $certName = $ENV{'WPR_CERT_FILE_NAME'};
	my $keyName = $ENV{'WPR_CERT_KEY_NAME'};

	if (-e $nginxConf)
	{
		# Add ssl certificates to NGINX config
		replaceFileContent('# bindings of static files', "ssl_certificate $certDir/$certName;\n    ssl_certificate_key $certDir/$keyName;\n", $nginxConf);
	}
}


sub replaceFileContent
{
	my ($source, $dest, $path) = @_;
	local $/ = undef;
	open (F,$path) || die "Error! Failed to open '${path}'. $! - Aborting.\n";
	my $file = <F>;
	close(F);

	my $n = ($file =~ s/$source/$dest/);
	if ($n > 0)
	{
		open(F,">$path");
		print F $file;
		close(F);
	}
}

sub addLineToFile
{
	my ($line, $path) = @_;
	open (F,">>$path") || die "Error! Failed to open '${path}'. $! - Aborting.\n";
	print F $line;
	close(F);
}
